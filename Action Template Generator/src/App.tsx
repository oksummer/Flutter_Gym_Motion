import { useEffect, useRef, useState } from "react";
import { FolderOpen, UploadCloud } from "lucide-react";
import { convertFileSrc } from "@tauri-apps/api/core";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { AnnotatePage } from "./pages/AnnotatePage";
import { JointsPage } from "./pages/JointsPage";
import { KnowledgePage } from "./pages/KnowledgePage";
import { RulesPage } from "./pages/RulesPage";
import { Sidebar } from "./components/Sidebar";
import { Topbar } from "./components/Topbar";
import { PaneResizer, storedPaneSize } from "./components/PaneResizer";
import { REQUIRED_PROMPT } from "./data/defaults";
import { chooseProject, chooseProjectSavePath, chooseVideo, exportTemplate, isTauri, loadAnalysis, loadProject, saveProject, startAnalysis, subscribeAnalysis, terminateAnalysis } from "./services/desktop";
import { useStudio } from "./state/StudioContext";
import type { LoadedProject, ProjectDocument } from "./types";

export type ProjectSaveState = "idle" | "dirty" | "saving" | "saved" | "error";

export default function App() {
  const studio = useStudio();
  const fileRef = useRef<HTMLInputElement>(null);
  const saveQueueRef = useRef<Promise<void>>(Promise.resolve());
  const saveRevisionRef = useRef(0);
  const suspendAutosaveRef = useRef(false);
  const lastSavedFingerprintRef = useRef<string | null>(null);
  const startupRestoreAttemptedRef = useRef(false);
  const persistProjectRef = useRef<(path: string, notify?: boolean) => Promise<string | null>>(async () => null);
  const [toast, setToast] = useState<string | null>(null);
  const [projectPath, setProjectPath] = useState<string | null>(null);
  const [projectSaveState, setProjectSaveState] = useState<ProjectSaveState>("idle");
  const [sidebarWidth, setSidebarWidth] = useState(() => storedPaneSize("studio.sidebarWidth", 220));

  useEffect(() => {
    if (!isTauri()) return;
    const unsubscribe = subscribeAnalysis(async (event) => {
      if (event.jobId !== studio.analysis.jobId) return;
      if (event.type === "progress" || event.type === "started") {
        studio.setAnalysis((status) => ({ ...status, running: true, percent: Number(event.percent || status.percent), message: event.message || status.message }));
      } else if (event.type === "error") {
        studio.setAnalysis((status) => ({ ...status, running: false, error: event.message || "分析失败", message: "分析失败" }));
        setToast(event.message || "分析失败");
      } else if (event.type === "completed" && event.result_path && event.video_path) {
        try {
          const payload = await loadAnalysis(event.result_path);
          studio.applyAnalysis(payload, event.result_path, event.video_path);
          studio.setVideoUrl(convertFileSrc(event.video_path));
          setToast("全帧骨骼、阶段建议与质量报告已生成");
        } catch (error) {
          studio.setAnalysis((status) => ({ ...status, running: false, error: String(error), message: "无法读取分析结果" }));
        }
      } else if (event.type === "process-exited") {
        studio.setAnalysis((status) => status.running ? { ...status, running: false, message: "分析已停止" } : status);
      }
    });
    return () => { unsubscribe.then((stop) => stop()); };
  }, [studio.analysis.jobId]);

  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => setToast(null), 3200);
    return () => window.clearTimeout(timer);
  }, [toast]);

  const probeDuration = (url: string) => {
    const media = document.createElement("video");
    media.preload = "metadata";
    media.onloadedmetadata = () => {
      const duration = Math.max(Math.round(media.duration * 1000), 100);
      studio.setDurationMs(duration);
      studio.setClipRange([0, duration]);
      media.remove();
    };
    media.src = url;
  };

  const projectDocument = (savedAt = ""): ProjectDocument => ({
    schema: "motion_project.coach.v1",
    savedAt,
    title: studio.title,
    actionType: studio.actionType,
    durationMs: studio.durationMs,
    clipRange: studio.clipRange,
    currentFrame: studio.currentFrame,
    page: studio.page,
    selectedPhaseId: studio.selectedPhaseId,
    selectedRuleId: studio.selectedRuleId,
    phases: studio.phases,
    rules: studio.rules,
    prompt: studio.prompt,
    promptOptions: studio.promptOptions,
    visibleMetrics: studio.visibleMetrics,
    analysisCompleted: Boolean(studio.analysis.sequencePath),
    timelineHeight: Number(localStorage.getItem("studio.timelineHeight")) || 270,
  });

  const projectFingerprint = (document: ProjectDocument) => JSON.stringify({ ...document, savedAt: "" });

  const persistProject = async (path: string, notify = false) => {
    const videoSource = studio.analysis.analyzedVideoPath || studio.videoPath;
    if (!videoSource) {
      if (notify) setToast("请先导入标准视频再保存工程");
      return null;
    }
    const document = projectDocument(new Date().toISOString());
    const fingerprint = projectFingerprint(document);
    const revision = ++saveRevisionRef.current;
    setProjectSaveState("saving");
    const operation = saveQueueRef.current
      .catch(() => undefined)
      .then(() => saveProject({
        projectPath: path,
        videoPath: videoSource,
        sequencePath: studio.analysis.sequencePath,
        document,
      }));
    saveQueueRef.current = operation.then(() => undefined, () => undefined);
    try {
      const savedPath = await operation;
      lastSavedFingerprintRef.current = fingerprint;
      if (revision === saveRevisionRef.current) setProjectSaveState("saved");
      setProjectPath(savedPath);
      localStorage.setItem("studio.lastProjectPath", savedPath);
      if (notify) setToast(`工程已保存：${savedPath}`);
      return savedPath;
    } catch (error) {
      if (revision === saveRevisionRef.current) setProjectSaveState("error");
      if (notify) setToast(`保存工程失败：${String(error)}`);
      throw error;
    }
  };
  persistProjectRef.current = persistProject;

  const restoreLoadedProject = (loaded: LoadedProject) => {
    const document = loaded.document;
    suspendAutosaveRef.current = true;
    studio.resetAnalysisData();
    if (loaded.analysisPayload && loaded.sequencePath) {
      studio.applyAnalysis(loaded.analysisPayload, loaded.sequencePath, loaded.videoPath);
    }
    studio.setVideoPath(loaded.videoPath);
    studio.setVideoUrl(convertFileSrc(loaded.videoPath));
    studio.setTitle(document.title);
    studio.setActionType(document.actionType);
    studio.setDurationMs(document.durationMs);
    studio.setClipRange(document.clipRange);
    studio.setCurrentFrame(document.currentFrame);
    studio.setPhases(document.phases);
    studio.setRules(document.rules);
    studio.setPrompt(document.prompt);
    studio.setPromptOptions(document.promptOptions);
    studio.setVisibleMetrics(document.visibleMetrics);
    studio.setSelectedPhaseId(document.selectedPhaseId);
    studio.setSelectedRuleId(document.selectedRuleId);
    studio.setPage(document.page);
    studio.setPlaying(false);
    localStorage.setItem("studio.timelineHeight", String(document.timelineHeight || 270));
    setProjectPath(loaded.projectPath);
    setProjectSaveState("saved");
    lastSavedFingerprintRef.current = projectFingerprint(document);
    localStorage.setItem("studio.lastProjectPath", loaded.projectPath);
    window.setTimeout(() => { suspendAutosaveRef.current = false; }, 250);
  };

  const openProjectFile = async (path?: string, restoringStartup = false) => {
    if (!isTauri()) {
      if (!restoringStartup) setToast("工程文件仅支持在 Tauri 桌面端打开");
      return;
    }
    try {
      if (!restoringStartup && projectPath && projectSaveState !== "saved") {
        await persistProject(projectPath);
      }
      const selectedPath = path || await chooseProject();
      if (!selectedPath) return;
      const loaded = await loadProject(selectedPath);
      restoreLoadedProject(loaded);
      if (!restoringStartup) setToast(`工程已打开：${loaded.document.title}`);
    } catch (error) {
      if (restoringStartup) localStorage.removeItem("studio.lastProjectPath");
      else setToast(`打开工程失败：${String(error)}`);
    }
  };

  const saveProjectFile = async () => {
    if (!isTauri()) {
      setToast("工程文件仅支持在 Tauri 桌面端保存");
      return;
    }
    const path = projectPath || await chooseProjectSavePath(studio.title);
    if (!path) return;
    await persistProject(path, true).catch(() => undefined);
  };

  useEffect(() => {
    if (startupRestoreAttemptedRef.current || !isTauri()) return;
    startupRestoreAttemptedRef.current = true;
    const lastProjectPath = localStorage.getItem("studio.lastProjectPath");
    if (lastProjectPath) void openProjectFile(lastProjectPath, true);
  }, []);

  useEffect(() => {
    if (!isTauri()) return;
    const unlisten = getCurrentWindow().onCloseRequested(async (event) => {
      if (!projectPath) return;
      event.preventDefault();
      try {
        await persistProjectRef.current(projectPath);
        await getCurrentWindow().destroy();
      } catch (error) {
        setProjectSaveState("error");
        setToast(`关闭前保存工程失败：${String(error)}`);
      }
    });
    return () => { void unlisten.then((stop) => stop()); };
  }, [projectPath]);

  useEffect(() => {
    if (suspendAutosaveRef.current || !projectPath || studio.playing || studio.analysis.running) return;
    const document = projectDocument();
    const fingerprint = projectFingerprint(document);
    if (fingerprint === lastSavedFingerprintRef.current) return;
    setProjectSaveState("dirty");
    const timer = window.setTimeout(() => {
      void persistProject(projectPath).catch(() => undefined);
    }, 900);
    return () => window.clearTimeout(timer);
  }, [
    projectPath,
    studio.title,
    studio.actionType,
    studio.durationMs,
    studio.clipRange,
    studio.currentFrame,
    studio.page,
    studio.selectedPhaseId,
    studio.selectedRuleId,
    studio.phases,
    studio.rules,
    studio.prompt,
    studio.promptOptions,
    studio.visibleMetrics,
    studio.playing,
    studio.analysis.running,
    studio.analysis.sequencePath,
    studio.analysis.analyzedVideoPath,
    studio.videoPath,
  ]);

  const openVideo = async () => {
    if (!isTauri()) { fileRef.current?.click(); return; }
    try {
      const selected = await chooseVideo();
      if (!selected) return;
      if (projectPath && projectSaveState !== "saved") await persistProject(projectPath);
      setProjectPath(null);
      setProjectSaveState("idle");
      lastSavedFingerprintRef.current = null;
      studio.resetAnalysisData();
      studio.setVideoPath(selected.path);
      studio.setVideoUrl(selected.url);
      studio.setTitle(selected.path.split(/[\\/]/).pop()?.replace(/\.[^.]+$/, "") || studio.title);
      studio.setAnalysis((status) => ({ ...status, sequencePath: null, analyzedVideoPath: null, percent: 0, message: "视频已导入，等待运行分析", error: null }));
      probeDuration(selected.url);
    } catch (error) { setToast(`无法导入视频：${String(error)}`); }
  };

  const analyze = async () => {
    const analysisInputPath = studio.analysis.analyzedVideoPath || studio.videoPath;
    if (!analysisInputPath) return;
    if (!isTauri()) { setToast("浏览器预览模式不支持启动 Python，请使用 Tauri 桌面窗口"); return; }
    try {
      const job = await startAnalysis({ videoPath: analysisInputPath, title: studio.title, actionType: studio.actionType, clipStartMs: studio.clipRange[0], clipEndMs: studio.clipRange[1] });
      studio.setAnalysis((status) => ({ ...status, running: true, jobId: job.jobId, percent: 0, message: `正在使用 ${job.pythonPath} 分析`, error: null }));
    } catch (error) { setToast(String(error)); }
  };

  const cancel = async () => {
    if (!studio.analysis.jobId) return;
    try { await terminateAnalysis(studio.analysis.jobId); studio.setAnalysis((status) => ({ ...status, running: false, message: "分析已取消" })); }
    catch (error) { setToast(String(error)); }
  };

  const exportBundle = async () => {
    const { sequencePath, analyzedVideoPath } = studio.analysis;
    if (!sequencePath || !analyzedVideoPath) return;
    if (!studio.rules.length) {
      setToast("请至少配置一条反馈规则后再导出模板");
      return;
    }
    const invalidRule = studio.rules.find((rule) => {
      if (rule.scope === "action") return rule.phase_id !== null || rule.keyframe_id !== null || rule.window_frames !== 0;
      const phase = studio.phases.find((item) => item.id === rule.phase_id);
      if (!phase) return true;
      if (rule.scope === "phase") return rule.keyframe_id !== null || rule.window_frames !== 0;
      return !phase.keyframes?.some((keyframe) => keyframe.id === rule.keyframe_id) || rule.window_frames < 0 || rule.window_frames > 12;
    });
    if (invalidRule) {
      setToast(`规则“${invalidRule.name}”的阶段或标准帧映射无效`);
      studio.setPage("rules");
      studio.setSelectedRuleId(invalidRule.id);
      return;
    }
    const base = studio.prompt.includes(REQUIRED_PROMPT) ? studio.prompt : `${studio.prompt}\n\n${REQUIRED_PROMPT}`;
    const optimizedPrompt = [base, ...studio.promptOptions.filter((item) => item.enabled).map((item) => `## ${item.title}\n${item.content}`)].join("\n\n");
    try {
      const output = await exportTemplate({ title: studio.title, actionType: studio.actionType, sequencePath, videoPath: analyzedVideoPath, phases: studio.phases, rules: studio.rules, coachPrompt: optimizedPrompt });
      if (output) setToast(`模板已导出：${output}`);
    } catch (error) { setToast(String(error)); }
  };

  return (
    <div className="app-shell" style={{ gridTemplateColumns: `${sidebarWidth}px 7px minmax(0, 1fr)`, "--sidebar-width": `${sidebarWidth}px` } as React.CSSProperties}>
      <Topbar onOpen={() => void openVideo()} onOpenProject={() => void openProjectFile()} onSaveProject={() => void saveProjectFile()} onAnalyze={() => void analyze()} onCancel={() => void cancel()} onExport={() => void exportBundle()} projectPath={projectPath} projectSaveState={projectSaveState} />
      <Sidebar />
      <PaneResizer orientation="vertical" value={sidebarWidth} defaultValue={220} minimum={180} maximum={320} storageKey="studio.sidebarWidth" label="调整侧边栏宽度" onChange={setSidebarWidth} />
      <div className="page-host">
        {!studio.videoPath && !studio.videoUrl ? <div className="project-empty"><div className="empty-icon"><UploadCloud size={25} /></div><h1>导入标准动作视频</h1><p>导入后可以裁切视频并运行全帧姿态分析。也可以打开已有工程继续编辑。</p><div className="empty-actions"><button onClick={() => void openProjectFile()}><FolderOpen size={15} />打开工程</button><button className="primary" onClick={() => void openVideo()}><UploadCloud size={15} />选择视频</button></div></div> : <>
          {studio.page === "annotate" ? <AnnotatePage /> : null}
          {studio.page === "joints" ? <JointsPage /> : null}
          {studio.page === "rules" ? <RulesPage /> : null}
          {studio.page === "knowledge" ? <KnowledgePage /> : null}
        </>}
      </div>
      <input ref={fileRef} hidden type="file" accept="video/*" onChange={(event) => {
        const file = event.target.files?.[0]; if (!file) return;
        const url = URL.createObjectURL(file); setProjectPath(null); setProjectSaveState("idle"); lastSavedFingerprintRef.current = null; studio.resetAnalysisData(); studio.setVideoUrl(url); studio.setVideoPath(null); studio.setTitle(file.name.replace(/\.[^.]+$/, "")); probeDuration(url); setToast("视频已载入预览；完整分析请在 Tauri 桌面端运行");
      }} />
      {studio.analysis.running ? <div className="global-progress"><i style={{ width: `${studio.analysis.percent}%` }} /></div> : null}
      {toast ? <div className="toast">{toast}</div> : null}
    </div>
  );
}
