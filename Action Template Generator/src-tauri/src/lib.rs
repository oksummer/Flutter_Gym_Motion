use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{
    collections::HashMap,
    fs::{self, File},
    hash::{Hash, Hasher},
    io::{BufRead, BufReader, Read, Write},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{Arc, Mutex},
};
use tauri::{AppHandle, Emitter, Manager};
use uuid::Uuid;
use zip::{write::FileOptions, CompressionMethod, ZipWriter};

#[cfg(windows)]
use std::os::windows::process::CommandExt;

const SCHEMA: &str = "motion_bundle.coach.v2";
const PROJECT_SCHEMA: &str = "motion_project.coach.v1";
const REQUIRED_PROMPT: &str = "根据输出的反馈，参考对应纠正方法和训练步骤对学生进行指导";

#[derive(Default)]
struct AnalysisState {
    jobs: Arc<Mutex<HashMap<String, u32>>>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct AnalysisRequest {
    video_path: String,
    title: String,
    action_type: String,
    clip_start_ms: f64,
    clip_end_ms: Option<f64>,
    python_path: Option<String>,
}

fn normalize_milliseconds(value: f64, label: &str, round_up: bool) -> Result<u64, String> {
    if !value.is_finite() || value < 0.0 {
        return Err(format!("{label}无效"));
    }

    let normalized = if round_up {
        value.ceil()
    } else {
        value.floor()
    };
    if normalized > u64::MAX as f64 {
        return Err(format!("{label}超出支持范围"));
    }
    Ok(normalized as u64)
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct AnalysisJob {
    job_id: String,
    workspace_path: String,
    python_path: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ThumbnailRequest {
    video_path: String,
    count: usize,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct CommitTrimRequest {
    video_path: String,
    clip_start_ms: f64,
    clip_end_ms: f64,
    payload: Option<Value>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct CommitTrimResult {
    video_path: String,
    sequence_path: Option<String>,
}

#[derive(Clone, Debug)]
struct PythonRuntime {
    program: String,
    prefix_args: Vec<String>,
    executable: String,
}

impl PythonRuntime {
    fn label(&self) -> String {
        if self.prefix_args.is_empty() {
            self.program.clone()
        } else {
            format!("{} {}", self.program, self.prefix_args.join(" "))
        }
    }
}

fn push_python_candidate(
    candidates: &mut Vec<PythonRuntime>,
    program: impl Into<String>,
    prefix_args: Vec<String>,
) {
    let program = program.into();
    if program.trim().is_empty() {
        return;
    }
    let duplicate = candidates.iter().any(|candidate| {
        candidate.program.eq_ignore_ascii_case(&program) && candidate.prefix_args == prefix_args
    });
    if !duplicate {
        candidates.push(PythonRuntime {
            executable: program.clone(),
            program,
            prefix_args,
        });
    }
}

fn probe_python(mut runtime: PythonRuntime) -> Result<PythonRuntime, String> {
    let mut command = Command::new(&runtime.program);
    command
        .args(&runtime.prefix_args)
        .args([
            "-c",
            "import sys, cv2, mediapipe; print(sys.executable); print(cv2.__version__); print(mediapipe.__version__)",
        ])
        .env("PYTHONUTF8", "1")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    #[cfg(windows)]
    {
        command.creation_flags(0x08000000);
    }

    let output = command
        .output()
        .map_err(|error| format!("{}: {error}", runtime.label()))?;
    if !output.status.success() {
        let detail = String::from_utf8_lossy(&output.stderr).trim().to_string();
        return Err(if detail.is_empty() {
            format!("{}: 缺少 cv2 或 mediapipe", runtime.label())
        } else {
            format!("{}: {detail}", runtime.label())
        });
    }

    if let Some(executable) = String::from_utf8_lossy(&output.stdout)
        .lines()
        .next()
        .map(str::trim)
        .filter(|line| !line.is_empty())
    {
        runtime.executable = executable.to_string();
    }
    Ok(runtime)
}

fn resolve_python(requested: Option<String>) -> Result<PythonRuntime, String> {
    let mut candidates = Vec::new();
    if let Some(path) = requested.filter(|path| !path.trim().is_empty()) {
        push_python_candidate(&mut candidates, path, Vec::new());
    }
    if let Ok(path) = std::env::var("MOTION_STUDIO_PYTHON") {
        push_python_candidate(&mut candidates, path, Vec::new());
    }
    if let Ok(virtual_env) = std::env::var("VIRTUAL_ENV") {
        #[cfg(windows)]
        push_python_candidate(
            &mut candidates,
            PathBuf::from(&virtual_env)
                .join("Scripts")
                .join("python.exe")
                .to_string_lossy()
                .into_owned(),
            Vec::new(),
        );
        #[cfg(not(windows))]
        push_python_candidate(
            &mut candidates,
            PathBuf::from(&virtual_env)
                .join("bin")
                .join("python")
                .to_string_lossy()
                .into_owned(),
            Vec::new(),
        );
    }

    #[cfg(windows)]
    {
        if let Ok(local_app_data) = std::env::var("LOCALAPPDATA") {
            for version in ["Python313", "Python312", "Python311", "Python310"] {
                let path = PathBuf::from(&local_app_data)
                    .join("Programs")
                    .join("Python")
                    .join(version)
                    .join("python.exe");
                if path.is_file() {
                    push_python_candidate(
                        &mut candidates,
                        path.to_string_lossy().into_owned(),
                        Vec::new(),
                    );
                }
            }
        }
        for version in ["-3.13", "-3.12", "-3.11", "-3.10"] {
            push_python_candidate(&mut candidates, "py", vec![version.to_string()]);
        }
        push_python_candidate(&mut candidates, "python", Vec::new());
    }
    #[cfg(not(windows))]
    {
        push_python_candidate(&mut candidates, "python3", Vec::new());
        push_python_candidate(&mut candidates, "python", Vec::new());
    }

    let mut failures = Vec::new();
    for candidate in candidates {
        match probe_python(candidate) {
            Ok(runtime) => return Ok(runtime),
            Err(error) => failures.push(error),
        }
    }

    let checked = failures
        .iter()
        .map(|failure| format!("- {failure}"))
        .collect::<Vec<_>>()
        .join("\n");
    Err(format!(
        "未找到同时安装 OpenCV 与 MediaPipe 的 Python 环境。\n请执行：python -m pip install -r requirements-sidecar.txt\n也可用 MOTION_STUDIO_PYTHON 指定解释器绝对路径。\n\n已检查：\n{checked}"
    ))
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ExportRequest {
    output_path: String,
    sequence_path: String,
    video_path: String,
    title: String,
    action_type: String,
    phases: Value,
    rules: Value,
    coach_prompt: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct SaveProjectRequest {
    project_path: String,
    video_path: String,
    sequence_path: Option<String>,
    document: Value,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct LoadedProject {
    project_path: String,
    video_path: String,
    sequence_path: Option<String>,
    document: Value,
    analysis_payload: Option<Value>,
}

fn development_assets() -> (PathBuf, PathBuf) {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .expect("src-tauri has a parent directory")
        .to_path_buf();
    (
        root.join("python").join("sidecar.py"),
        root.join("pose_landmarker_heavy.task"),
    )
}

fn resolve_assets(app: &AppHandle) -> Result<(PathBuf, PathBuf), String> {
    let (dev_script, dev_model) = development_assets();
    if dev_script.exists() && dev_model.exists() {
        return Ok((dev_script, dev_model));
    }
    let resources = app
        .path()
        .resource_dir()
        .map_err(|error| error.to_string())?;
    let script = resources.join("python").join("sidecar.py");
    let model = resources.join("pose_landmarker_heavy.task");
    if !script.exists() || !model.exists() {
        return Err("找不到 Python sidecar 或 MediaPipe 模型资源".into());
    }
    Ok((script, model))
}

fn emit_line(app: &AppHandle, job_id: &str, line: &str) {
    let mut payload = serde_json::from_str::<Value>(line)
        .unwrap_or_else(|_| serde_json::json!({"type":"log","message":line}));
    if let Some(object) = payload.as_object_mut() {
        object.insert("jobId".into(), Value::String(job_id.to_string()));
    }
    let _ = app.emit("analysis-event", payload);
}

#[tauri::command]
fn start_analysis(
    app: AppHandle,
    state: tauri::State<'_, AnalysisState>,
    request: AnalysisRequest,
) -> Result<AnalysisJob, String> {
    let clip_start_ms = normalize_milliseconds(request.clip_start_ms, "视频裁切开始时间", false)?;
    let clip_end_ms = request
        .clip_end_ms
        .map(|value| normalize_milliseconds(value, "视频裁切结束时间", true))
        .transpose()?;
    if clip_end_ms.is_some_and(|end| end <= clip_start_ms) {
        return Err("视频裁切结束时间必须晚于开始时间".into());
    }

    let video = PathBuf::from(&request.video_path);
    if !video.is_file() {
        return Err("请选择有效的视频文件".into());
    }
    let (script, model) = resolve_assets(&app)?;
    let job_id = Uuid::new_v4().to_string();
    let workspace = app
        .path()
        .app_local_data_dir()
        .map_err(|error| error.to_string())?
        .join("analysis")
        .join(&job_id);
    fs::create_dir_all(&workspace).map_err(|error| error.to_string())?;

    let python = resolve_python(request.python_path)?;
    let mut command = Command::new(&python.program);
    command
        .args(&python.prefix_args)
        .arg(script)
        .arg("analyze")
        .arg("--input")
        .arg(&video)
        .arg("--model")
        .arg(model)
        .arg("--output")
        .arg(&workspace)
        .arg("--title")
        .arg(&request.title)
        .arg("--action-type")
        .arg(&request.action_type)
        .arg("--clip-start-ms")
        .arg(clip_start_ms.to_string())
        .env("PYTHONUTF8", "1")
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    if let Some(end) = clip_end_ms {
        command.arg("--clip-end-ms").arg(end.to_string());
    }
    #[cfg(windows)]
    {
        command.creation_flags(0x08000000);
    }

    let mut child = command
        .spawn()
        .map_err(|error| format!("无法启动 Python 分析进程：{error}"))?;
    let pid = child.id();
    let stdout = child.stdout.take().ok_or("无法读取 Python 分析进度")?;
    state
        .jobs
        .lock()
        .map_err(|_| "分析任务状态不可用")?
        .insert(job_id.clone(), pid);

    let app_handle = app.clone();
    let task_id = job_id.clone();
    let jobs = state.jobs.clone();
    std::thread::spawn(move || {
        let reader = BufReader::new(stdout);
        for line in reader.lines().map_while(Result::ok) {
            emit_line(&app_handle, &task_id, &line);
        }
        let status = child.wait();
        if let Ok(mut active) = jobs.lock() {
            active.remove(&task_id);
        }
        if !matches!(status, Ok(code) if code.success()) {
            let _ = app_handle.emit(
                "analysis-event",
                serde_json::json!({
                    "type":"process-exited",
                    "jobId":task_id,
                    "message":"Python 分析进程已结束"
                }),
            );
        }
    });

    Ok(AnalysisJob {
        job_id,
        workspace_path: workspace.to_string_lossy().into_owned(),
        python_path: python.executable,
    })
}

#[tauri::command]
async fn generate_timeline_thumbnails(
    app: AppHandle,
    request: ThumbnailRequest,
) -> Result<Vec<String>, String> {
    tauri::async_runtime::spawn_blocking(move || generate_timeline_thumbnails_sync(app, request))
        .await
        .map_err(|error| format!("时间线缩略图任务异常结束：{error}"))?
}

fn generate_timeline_thumbnails_sync(
    app: AppHandle,
    request: ThumbnailRequest,
) -> Result<Vec<String>, String> {
    use std::collections::hash_map::DefaultHasher;

    let video = PathBuf::from(&request.video_path);
    if !video.is_file() {
        return Err("请选择有效的视频文件".into());
    }
    let count = request.count.clamp(12, 120);
    let metadata = fs::metadata(&video).map_err(|error| error.to_string())?;
    let mut hasher = DefaultHasher::new();
    video.to_string_lossy().hash(&mut hasher);
    metadata.len().hash(&mut hasher);
    metadata.modified().ok().hash(&mut hasher);
    count.hash(&mut hasher);
    let output_dir = app
        .path()
        .app_cache_dir()
        .map_err(|error| error.to_string())?
        .join("timeline-thumbnails")
        .join(format!("{:016x}", hasher.finish()));
    fs::create_dir_all(&output_dir).map_err(|error| error.to_string())?;
    let completion_marker = output_dir.join(".complete");

    let read_cached = || -> Result<Vec<String>, String> {
        let mut paths = fs::read_dir(&output_dir)
            .map_err(|error| error.to_string())?
            .filter_map(Result::ok)
            .map(|entry| entry.path())
            .filter(|path| path.extension().and_then(|value| value.to_str()) == Some("jpg"))
            .collect::<Vec<_>>();
        paths.sort();
        Ok(paths
            .into_iter()
            .map(|path| path.to_string_lossy().into_owned())
            .collect())
    };
    let cached = read_cached()?;
    if completion_marker.is_file() && !cached.is_empty() {
        return Ok(cached);
    }

    let (script, _) = resolve_assets(&app)?;
    let python = resolve_python(None)?;
    let mut command = Command::new(&python.program);
    command
        .args(&python.prefix_args)
        .arg(script)
        .arg("thumbnails")
        .arg("--input")
        .arg(&video)
        .arg("--output")
        .arg(&output_dir)
        .arg("--count")
        .arg(count.to_string())
        .env("PYTHONUTF8", "1")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped());
    #[cfg(windows)]
    {
        command.creation_flags(0x08000000);
    }
    let output = command
        .output()
        .map_err(|error| format!("无法启动缩略图生成进程：{error}"))?;
    if !output.status.success() {
        return Err(format!(
            "生成时间线缩略图失败：{}",
            String::from_utf8_lossy(&output.stderr).trim()
        ));
    }
    fs::write(completion_marker, b"ok").map_err(|error| error.to_string())?;
    read_cached()
}

#[tauri::command]
fn terminate_analysis(
    state: tauri::State<'_, AnalysisState>,
    job_id: String,
) -> Result<(), String> {
    let pid = state
        .jobs
        .lock()
        .map_err(|_| "分析任务状态不可用")?
        .get(&job_id)
        .copied()
        .ok_or("分析任务已经结束")?;
    #[cfg(windows)]
    let status = Command::new("taskkill")
        .args(["/PID", &pid.to_string(), "/T", "/F"])
        .creation_flags(0x08000000)
        .status();
    #[cfg(not(windows))]
    let status = Command::new("kill")
        .args(["-TERM", &pid.to_string()])
        .status();
    status
        .map_err(|error| error.to_string())?
        .success()
        .then_some(())
        .ok_or_else(|| "无法终止分析任务".into())
}

#[tauri::command]
fn load_analysis_result(path: String) -> Result<Value, String> {
    let content = fs::read_to_string(path).map_err(|error| error.to_string())?;
    serde_json::from_str(&content).map_err(|error| error.to_string())
}

fn commit_trim_sync(
    app: AppHandle,
    request: CommitTrimRequest,
) -> Result<CommitTrimResult, String> {
    let start_ms = normalize_milliseconds(request.clip_start_ms, "视频裁切开始时间", false)?;
    let end_ms = normalize_milliseconds(request.clip_end_ms, "视频裁切结束时间", true)?;
    if end_ms <= start_ms {
        return Err("视频裁切结束时间必须晚于开始时间".into());
    }
    let source = PathBuf::from(&request.video_path);
    if !source.is_file() {
        return Err("找不到需要裁切的视频文件".into());
    }
    if request
        .payload
        .as_ref()
        .is_some_and(|payload| payload.get("schema").and_then(Value::as_str) != Some(SCHEMA))
    {
        return Err(format!("动作序列必须使用 {SCHEMA}"));
    }

    let output_dir = app
        .path()
        .app_local_data_dir()
        .map_err(|error| error.to_string())?
        .join("trims")
        .join(Uuid::new_v4().to_string());
    fs::create_dir_all(&output_dir).map_err(|error| error.to_string())?;
    let video_path = output_dir.join("video.mp4");
    let duration_seconds = (end_ms - start_ms) as f64 / 1000.0;
    let mut command = Command::new("ffmpeg");
    command
        .arg("-y")
        .arg("-i")
        .arg(&source)
        .arg("-ss")
        .arg(format!("{:.6}", start_ms as f64 / 1000.0))
        .arg("-t")
        .arg(format!("{duration_seconds:.6}"))
        .args([
            "-map", "0:v:0", "-an", "-c:v", "libx264", "-preset", "fast", "-crf", "20",
        ])
        .args(["-pix_fmt", "yuv420p", "-movflags", "+faststart"])
        .arg(&video_path)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped());
    #[cfg(windows)]
    {
        command.creation_flags(0x08000000);
    }
    let output = command.output().map_err(|error| {
        fs::remove_dir_all(&output_dir).ok();
        format!("无法启动 FFmpeg 完成视频裁切：{error}")
    })?;
    if !output.status.success() || !video_path.is_file() {
        let detail = String::from_utf8_lossy(&output.stderr);
        fs::remove_dir_all(&output_dir).ok();
        return Err(format!(
            "视频裁切失败：{}",
            detail.lines().last().unwrap_or("FFmpeg 未生成输出文件")
        ));
    }

    let sequence_path = if let Some(payload) = request.payload {
        let path = output_dir.join("sequence.json");
        let content = serde_json::to_vec_pretty(&payload).map_err(|error| error.to_string())?;
        fs::write(&path, content).map_err(|error| error.to_string())?;
        Some(path.to_string_lossy().into_owned())
    } else {
        None
    };

    Ok(CommitTrimResult {
        video_path: video_path.to_string_lossy().into_owned(),
        sequence_path,
    })
}

#[tauri::command]
async fn commit_trim(
    app: AppHandle,
    request: CommitTrimRequest,
) -> Result<CommitTrimResult, String> {
    tauri::async_runtime::spawn_blocking(move || commit_trim_sync(app, request))
        .await
        .map_err(|error| format!("视频裁切任务异常结束：{error}"))?
}

fn add_bytes(
    archive: &mut ZipWriter<File>,
    name: &str,
    bytes: &[u8],
    compression: CompressionMethod,
) -> Result<(), String> {
    archive
        .start_file(name, FileOptions::default().compression_method(compression))
        .map_err(|error| error.to_string())?;
    archive.write_all(bytes).map_err(|error| error.to_string())
}

fn add_file(
    archive: &mut ZipWriter<File>,
    name: &str,
    source: &Path,
    compression: CompressionMethod,
) -> Result<(), String> {
    archive
        .start_file(name, FileOptions::default().compression_method(compression))
        .map_err(|error| error.to_string())?;
    let mut file = File::open(source).map_err(|error| error.to_string())?;
    std::io::copy(&mut file, archive).map_err(|error| error.to_string())?;
    Ok(())
}

fn save_project_sync(request: SaveProjectRequest) -> Result<String, String> {
    if request.document.get("schema").and_then(Value::as_str) != Some(PROJECT_SCHEMA) {
        return Err(format!("工程文档必须使用 {PROJECT_SCHEMA}"));
    }
    let video_path = PathBuf::from(&request.video_path);
    if !video_path.is_file() {
        return Err("工程缺少有效的标准视频".into());
    }
    let sequence_path = request
        .sequence_path
        .as_deref()
        .filter(|path| !path.trim().is_empty())
        .map(PathBuf::from);
    if let Some(path) = &sequence_path {
        if !path.is_file() {
            return Err("工程引用的动作序列不存在".into());
        }
        let sequence: Value =
            serde_json::from_slice(&fs::read(path).map_err(|error| error.to_string())?)
                .map_err(|error| format!("动作序列 JSON 无效：{error}"))?;
        if sequence.get("schema").and_then(Value::as_str) != Some(SCHEMA) {
            return Err(format!("工程动作序列必须使用 {SCHEMA}"));
        }
    }

    let output = PathBuf::from(&request.project_path).with_extension("mp");
    if let Some(parent) = output.parent() {
        fs::create_dir_all(parent).map_err(|error| error.to_string())?;
    }
    let temporary = output.with_extension("mp.tmp");
    if temporary.exists() {
        fs::remove_file(&temporary).map_err(|error| error.to_string())?;
    }
    let file = File::create(&temporary).map_err(|error| error.to_string())?;
    let mut archive = ZipWriter::new(file);
    add_bytes(
        &mut archive,
        "project.json",
        &serde_json::to_vec_pretty(&request.document).map_err(|error| error.to_string())?,
        CompressionMethod::Deflated,
    )?;
    let video_extension = video_path
        .extension()
        .and_then(|value| value.to_str())
        .filter(|value| {
            value.len() <= 8
                && value
                    .chars()
                    .all(|character| character.is_ascii_alphanumeric())
        })
        .unwrap_or("mp4")
        .to_ascii_lowercase();
    add_file(
        &mut archive,
        &format!("video/source.{video_extension}"),
        &video_path,
        CompressionMethod::Stored,
    )?;
    if let Some(path) = sequence_path {
        add_file(
            &mut archive,
            "analysis/sequence.json",
            &path,
            CompressionMethod::Deflated,
        )?;
    }
    archive.finish().map_err(|error| error.to_string())?;
    if output.exists() {
        fs::remove_file(&output).map_err(|error| error.to_string())?;
    }
    fs::rename(&temporary, &output).map_err(|error| error.to_string())?;
    Ok(output.to_string_lossy().into_owned())
}

#[tauri::command]
async fn save_project(request: SaveProjectRequest) -> Result<String, String> {
    tauri::async_runtime::spawn_blocking(move || save_project_sync(request))
        .await
        .map_err(|error| format!("保存工程任务异常结束：{error}"))?
}

fn load_project_sync(project_path: PathBuf, output_dir: PathBuf) -> Result<LoadedProject, String> {
    if !project_path.is_file() {
        return Err("工程文件不存在".into());
    }
    let file = File::open(&project_path).map_err(|error| error.to_string())?;
    let mut archive =
        zip::ZipArchive::new(file).map_err(|error| format!("工程文件已损坏：{error}"))?;
    let document: Value = {
        let mut entry = archive
            .by_name("project.json")
            .map_err(|_| "工程缺少 project.json".to_string())?;
        let mut content = String::new();
        entry
            .read_to_string(&mut content)
            .map_err(|error| error.to_string())?;
        serde_json::from_str(&content).map_err(|error| format!("project.json 无效：{error}"))?
    };
    if document.get("schema").and_then(Value::as_str) != Some(PROJECT_SCHEMA) {
        return Err(format!("仅支持 {PROJECT_SCHEMA} 工程"));
    }
    let names = (0..archive.len())
        .map(|index| {
            archive
                .by_index(index)
                .map(|entry| entry.name().to_string())
        })
        .collect::<Result<Vec<_>, _>>()
        .map_err(|error| error.to_string())?;
    let video_entry = names
        .iter()
        .find(|name| name.starts_with("video/source.") && !name.ends_with('/'))
        .cloned()
        .ok_or("工程缺少标准视频")?;
    let extension = Path::new(&video_entry)
        .extension()
        .and_then(|value| value.to_str())
        .unwrap_or("mp4");
    fs::create_dir_all(&output_dir).map_err(|error| error.to_string())?;
    let extracted_video = output_dir.join(format!("source.{extension}"));
    {
        let mut source = archive
            .by_name(&video_entry)
            .map_err(|error| error.to_string())?;
        let mut destination = File::create(&extracted_video).map_err(|error| error.to_string())?;
        std::io::copy(&mut source, &mut destination).map_err(|error| error.to_string())?;
    }

    let has_sequence = names.iter().any(|name| name == "analysis/sequence.json");
    let (sequence_path, analysis_payload) = if has_sequence {
        let extracted_sequence = output_dir.join("sequence.json");
        {
            let mut source = archive
                .by_name("analysis/sequence.json")
                .map_err(|error| error.to_string())?;
            let mut destination =
                File::create(&extracted_sequence).map_err(|error| error.to_string())?;
            std::io::copy(&mut source, &mut destination).map_err(|error| error.to_string())?;
        }
        let payload: Value = serde_json::from_slice(
            &fs::read(&extracted_sequence).map_err(|error| error.to_string())?,
        )
        .map_err(|error| format!("工程动作序列无效：{error}"))?;
        if payload.get("schema").and_then(Value::as_str) != Some(SCHEMA) {
            return Err(format!("工程动作序列必须使用 {SCHEMA}"));
        }
        (
            Some(extracted_sequence.to_string_lossy().into_owned()),
            Some(payload),
        )
    } else {
        (None, None)
    };

    Ok(LoadedProject {
        project_path: project_path.to_string_lossy().into_owned(),
        video_path: extracted_video.to_string_lossy().into_owned(),
        sequence_path,
        document,
        analysis_payload,
    })
}

#[tauri::command]
async fn load_project(app: AppHandle, project_path: String) -> Result<LoadedProject, String> {
    let output_dir = app
        .path()
        .app_local_data_dir()
        .map_err(|error| error.to_string())?
        .join("projects")
        .join(Uuid::new_v4().to_string());
    tauri::async_runtime::spawn_blocking(move || {
        load_project_sync(PathBuf::from(project_path), output_dir)
    })
    .await
    .map_err(|error| format!("打开工程任务异常结束：{error}"))?
}

#[tauri::command]
fn export_bundle(request: ExportRequest) -> Result<String, String> {
    let source_sequence = fs::read(&request.sequence_path).map_err(|error| error.to_string())?;
    let mut sequence: Value =
        serde_json::from_slice(&source_sequence).map_err(|error| error.to_string())?;
    if sequence.get("schema").and_then(Value::as_str) != Some(SCHEMA) {
        return Err("sequence.json 不是 motion_bundle.coach.v2".into());
    }
    if !request.phases.is_array() {
        return Err("动作阶段必须是数组".into());
    }
    if !request.rules.is_array() {
        return Err("反馈规则必须是数组".into());
    }
    if !request.coach_prompt.contains(REQUIRED_PROMPT) {
        return Err(format!("智能提示词必须包含：{REQUIRED_PROMPT}"));
    }
    let video_path = Path::new(&request.video_path);
    if !video_path.is_file() {
        return Err("分析结果中缺少 video.mp4".into());
    }
    sequence["template_phases"] = request.phases;
    sequence["metadata"]["title"] = Value::String(request.title);
    sequence["metadata"]["action_type"] = Value::String(request.action_type);
    let sequence_bytes = serde_json::to_vec_pretty(&sequence).map_err(|error| error.to_string())?;

    let output = PathBuf::from(&request.output_path).with_extension("mb");
    if let Some(parent) = output.parent() {
        fs::create_dir_all(parent).map_err(|error| error.to_string())?;
    }
    let temporary = output.with_extension("mb.tmp");
    let file = File::create(&temporary).map_err(|error| error.to_string())?;
    let mut archive = ZipWriter::new(file);
    add_bytes(
        &mut archive,
        "sequence.json",
        &sequence_bytes,
        CompressionMethod::Deflated,
    )?;
    add_bytes(
        &mut archive,
        "rules.json",
        &serde_json::to_vec_pretty(&request.rules).map_err(|error| error.to_string())?,
        CompressionMethod::Deflated,
    )?;
    add_bytes(
        &mut archive,
        "coach_prompt.md",
        request.coach_prompt.as_bytes(),
        CompressionMethod::Deflated,
    )?;
    let mut video = File::open(video_path).map_err(|error| error.to_string())?;
    let mut video_bytes = Vec::new();
    video
        .read_to_end(&mut video_bytes)
        .map_err(|error| error.to_string())?;
    add_bytes(
        &mut archive,
        "video.mp4",
        &video_bytes,
        CompressionMethod::Stored,
    )?;
    archive.finish().map_err(|error| error.to_string())?;
    if output.exists() {
        fs::remove_file(&output).map_err(|error| error.to_string())?;
    }
    fs::rename(&temporary, &output).map_err(|error| error.to_string())?;
    Ok(output.to_string_lossy().into_owned())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .manage(AnalysisState::default())
        .invoke_handler(tauri::generate_handler![
            start_analysis,
            generate_timeline_thumbnails,
            terminate_analysis,
            load_analysis_result,
            commit_trim,
            save_project,
            load_project,
            export_bundle
        ])
        .run(tauri::generate_context!())
        .expect("error while running Motion Template Studio");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn analysis_request_accepts_fractional_timeline_milliseconds() {
        let request: AnalysisRequest = serde_json::from_value(serde_json::json!({
            "videoPath": "standard.mp4",
            "title": "测试动作",
            "actionType": "custom",
            "clipStartMs": 3336.467889908257,
            "clipEndMs": 29090.125
        }))
        .expect("deserialize fractional timeline positions");

        assert_eq!(
            normalize_milliseconds(request.clip_start_ms, "开始时间", false).unwrap(),
            3336
        );
        assert_eq!(
            normalize_milliseconds(request.clip_end_ms.unwrap(), "结束时间", true).unwrap(),
            29091
        );
    }

    #[test]
    fn exports_strict_v2_bundle() {
        let root = std::env::temp_dir().join(format!("motion-studio-test-{}", Uuid::new_v4()));
        fs::create_dir_all(&root).expect("create test directory");
        let sequence_path = root.join("sequence.json");
        let video_path = root.join("video.mp4");
        let output_path = root.join("result.mb");
        fs::write(
            &sequence_path,
            serde_json::to_vec(&serde_json::json!({
                "schema": SCHEMA,
                "metadata": {"title":"测试"},
                "sequence": [],
                "feature_sequence": [],
                "feature_sequence_full_fps": [],
                "template_phases": [],
                "quality_report": {}
            }))
            .unwrap(),
        )
        .unwrap();
        fs::write(&video_path, b"video-bytes").unwrap();

        let exported = export_bundle(ExportRequest {
            output_path: output_path.to_string_lossy().into_owned(),
            sequence_path: sequence_path.to_string_lossy().into_owned(),
            video_path: video_path.to_string_lossy().into_owned(),
            title: "修改后的动作名称".into(),
            action_type: "edited_action".into(),
            phases: serde_json::json!([{"id":"manual_1","start_frame":0,"peak_frame":1,"end_frame":2}]),
            rules: serde_json::json!([]),
            coach_prompt: REQUIRED_PROMPT.into(),
        })
        .expect("export bundle");
        let file = File::open(exported).unwrap();
        let mut archive = zip::ZipArchive::new(file).unwrap();
        let mut names = (0..archive.len())
            .map(|index| archive.by_index(index).unwrap().name().to_string())
            .collect::<Vec<_>>();
        names.sort();
        assert_eq!(
            names,
            vec![
                "coach_prompt.md",
                "rules.json",
                "sequence.json",
                "video.mp4"
            ]
        );
        let mut sequence_file = archive.by_name("sequence.json").unwrap();
        let mut exported_sequence = String::new();
        sequence_file
            .read_to_string(&mut exported_sequence)
            .unwrap();
        let exported_json: Value = serde_json::from_str(&exported_sequence).unwrap();
        assert_eq!(exported_json["metadata"]["title"], "修改后的动作名称");
        assert_eq!(exported_json["template_phases"][0]["id"], "manual_1");
        fs::remove_dir_all(root).ok();
    }

    #[test]
    fn project_round_trip_embeds_video_sequence_and_editor_state() {
        let root = std::env::temp_dir().join(format!("motion-project-test-{}", Uuid::new_v4()));
        fs::create_dir_all(&root).expect("create test directory");
        let video_path = root.join("source.mp4");
        let sequence_path = root.join("sequence.json");
        let project_path = root.join("coach.mp");
        fs::write(&video_path, b"video-bytes").unwrap();
        fs::write(
            &sequence_path,
            serde_json::to_vec(&serde_json::json!({
                "schema": SCHEMA,
                "metadata": {"title":"测试工程"},
                "sequence": [],
                "feature_sequence": [],
                "feature_sequence_full_fps": [],
                "template_phases": [],
                "quality_report": {}
            }))
            .unwrap(),
        )
        .unwrap();
        let document = serde_json::json!({
            "schema": PROJECT_SCHEMA,
            "title": "测试工程",
            "rules": [{"id":"rule_1"}],
            "prompt": "coach"
        });

        let saved = save_project_sync(SaveProjectRequest {
            project_path: project_path.to_string_lossy().into_owned(),
            video_path: video_path.to_string_lossy().into_owned(),
            sequence_path: Some(sequence_path.to_string_lossy().into_owned()),
            document: document.clone(),
        })
        .expect("save project");
        let loaded =
            load_project_sync(PathBuf::from(saved), root.join("loaded")).expect("load project");

        assert_eq!(loaded.document, document);
        assert_eq!(loaded.analysis_payload.unwrap()["schema"], SCHEMA);
        assert_eq!(fs::read(loaded.video_path).unwrap(), b"video-bytes");
        assert!(PathBuf::from(loaded.sequence_path.unwrap()).is_file());
        fs::remove_dir_all(root).ok();
    }
}
