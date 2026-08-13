import { convertFileSrc, invoke } from "@tauri-apps/api/core";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";
import { open, save } from "@tauri-apps/plugin-dialog";
import type { AnalysisEvent, AnalysisPayload, FeedbackRule, LoadedProject, Phase, ProjectDocument } from "../types";

export const isTauri = () => "__TAURI_INTERNALS__" in window;

export async function chooseVideo(): Promise<{ path: string; url: string } | null> {
  if (!isTauri()) return null;
  const path = await open({
    multiple: false,
    directory: false,
    filters: [{ name: "标准动作视频", extensions: ["mp4", "mov", "avi", "mkv", "webm"] }],
  });
  return typeof path === "string" ? { path, url: convertFileSrc(path) } : null;
}

export async function chooseProject(): Promise<string | null> {
  if (!isTauri()) return null;
  const path = await open({
    multiple: false,
    directory: false,
    filters: [{ name: "动作模板工程", extensions: ["mp"] }],
  });
  return typeof path === "string" ? path : null;
}

export async function chooseProjectSavePath(title: string): Promise<string | null> {
  if (!isTauri()) return null;
  return save({
    defaultPath: `${title || "未命名动作"}.mp`,
    filters: [{ name: "动作模板工程", extensions: ["mp"] }],
  });
}

export async function saveProject(input: {
  projectPath: string;
  videoPath: string;
  sequencePath: string | null;
  document: ProjectDocument;
}): Promise<string> {
  return invoke("save_project", { request: input });
}

export async function loadProject(projectPath: string): Promise<LoadedProject> {
  return invoke("load_project", { projectPath });
}

export async function subscribeAnalysis(handler: (event: AnalysisEvent) => void): Promise<UnlistenFn> {
  return listen<AnalysisEvent>("analysis-event", (event) => handler(event.payload));
}

export async function startAnalysis(request: {
  videoPath: string;
  title: string;
  actionType: string;
  clipStartMs: number;
  clipEndMs: number;
}): Promise<{ jobId: string; workspacePath: string; pythonPath: string }> {
  if (!Number.isFinite(request.clipStartMs) || !Number.isFinite(request.clipEndMs)) {
    throw new Error("视频裁切时间无效");
  }

  // Timeline positions can contain sub-millisecond fractions. Preserve the
  // complete selected range when crossing the Rust/Python command boundary.
  const clipStartMs = Math.max(0, Math.floor(request.clipStartMs));
  const clipEndMs = Math.max(0, Math.ceil(request.clipEndMs));
  if (clipEndMs <= clipStartMs) {
    throw new Error("视频裁切结束时间必须晚于开始时间");
  }

  return invoke("start_analysis", {
    request: {
      ...request,
      clipStartMs,
      clipEndMs,
    },
  });
}

export async function terminateAnalysis(jobId: string) {
  await invoke("terminate_analysis", { jobId });
}

export async function loadAnalysis(path: string): Promise<AnalysisPayload> {
  return invoke("load_analysis_result", { path });
}

export async function loadTimelineThumbnails(videoPath: string, count = 60): Promise<string[]> {
  if (!isTauri()) return [];
  const paths = await invoke<string[]>("generate_timeline_thumbnails", {
    request: { videoPath, count },
  });
  return paths.map((path) => convertFileSrc(path));
}

export async function commitTrimMedia(request: {
  videoPath: string;
  clipStartMs: number;
  clipEndMs: number;
  payload: AnalysisPayload | null;
}): Promise<{ videoPath: string; videoUrl: string; sequencePath: string | null }> {
  const result = await invoke<{ videoPath: string; sequencePath: string | null }>("commit_trim", { request });
  return { ...result, videoUrl: convertFileSrc(result.videoPath) };
}

export async function exportTemplate(input: {
  title: string;
  actionType: string;
  sequencePath: string;
  videoPath: string;
  phases: Phase[];
  rules: FeedbackRule[];
  coachPrompt: string;
}): Promise<string | null> {
  const outputPath = await save({
    defaultPath: `${input.title || "动作模板"}.mb`,
    filters: [{ name: "动作模板包", extensions: ["mb"] }],
  });
  if (!outputPath) return null;
  return invoke("export_bundle", {
    request: {
      outputPath,
      title: input.title,
      actionType: input.actionType,
      sequencePath: input.sequencePath,
      videoPath: input.videoPath,
      phases: input.phases,
      rules: input.rules,
      coachPrompt: input.coachPrompt,
    },
  });
}
