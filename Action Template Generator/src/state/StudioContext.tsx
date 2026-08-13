import { createContext, useCallback, useContext, useEffect, useMemo, useState, type Dispatch, type ReactNode, type SetStateAction } from "react";
import {
  DEFAULT_COACH_PROMPT,
  DEFAULT_PROMPT_OPTIONS,
} from "../data/defaults";
import type { AnalysisPayload, FeatureRow, FeedbackRule, PageId, Phase, PoseFrame, PromptOption } from "../types";
import { normalizeNonOverlappingPhases } from "../utils/phases";
import { commitTrimMedia } from "../services/desktop";
import { trimAnalysis } from "../utils/trim";

type AnalysisStatus = {
  running: boolean;
  jobId: string | null;
  percent: number;
  message: string;
  error: string | null;
  sequencePath: string | null;
  analyzedVideoPath: string | null;
};

type StudioContextValue = {
  page: PageId;
  setPage: Dispatch<SetStateAction<PageId>>;
  title: string;
  setTitle: Dispatch<SetStateAction<string>>;
  actionType: string;
  setActionType: Dispatch<SetStateAction<string>>;
  videoPath: string | null;
  setVideoPath: Dispatch<SetStateAction<string | null>>;
  videoUrl: string | null;
  setVideoUrl: Dispatch<SetStateAction<string | null>>;
  durationMs: number;
  setDurationMs: Dispatch<SetStateAction<number>>;
  clipRange: [number, number];
  setClipRange: Dispatch<SetStateAction<[number, number]>>;
  currentFrame: number;
  setCurrentFrame: Dispatch<SetStateAction<number>>;
  playing: boolean;
  setPlaying: Dispatch<SetStateAction<boolean>>;
  frames: PoseFrame[];
  features: FeatureRow[];
  phases: Phase[];
  setPhases: Dispatch<SetStateAction<Phase[]>>;
  removePhase: (phaseId: string) => void;
  selectedPhaseId: string | null;
  setSelectedPhaseId: Dispatch<SetStateAction<string | null>>;
  rules: FeedbackRule[];
  setRules: Dispatch<SetStateAction<FeedbackRule[]>>;
  selectedRuleId: string | null;
  setSelectedRuleId: Dispatch<SetStateAction<string | null>>;
  prompt: string;
  setPrompt: Dispatch<SetStateAction<string>>;
  promptOptions: PromptOption[];
  setPromptOptions: Dispatch<SetStateAction<PromptOption[]>>;
  visibleMetrics: string[];
  setVisibleMetrics: Dispatch<SetStateAction<string[]>>;
  analysis: AnalysisStatus;
  setAnalysis: Dispatch<SetStateAction<AnalysisStatus>>;
  resetAnalysisData: () => void;
  applyAnalysis: (payload: AnalysisPayload, sequencePath: string, analyzedVideoPath: string) => void;
  commitClip: () => Promise<void>;
  undoClip: () => void;
  canUndoClip: boolean;
  trimRunning: boolean;
};

type TrimSnapshot = {
  videoPath: string | null;
  videoUrl: string | null;
  durationMs: number;
  clipRange: [number, number];
  currentFrame: number;
  frames: PoseFrame[];
  features: FeatureRow[];
  phases: Phase[];
  rules: FeedbackRule[];
  selectedPhaseId: string | null;
  selectedRuleId: string | null;
  analysis: AnalysisStatus;
  analysisPayload: AnalysisPayload | null;
};

const StudioContext = createContext<StudioContextValue | null>(null);

const defaultStatus: AnalysisStatus = {
  running: false,
  jobId: null,
  percent: 0,
  message: "等待导入标准动作视频",
  error: null,
  sequencePath: null,
  analyzedVideoPath: null,
};

function readSaved<T>(key: string, fallback: T): T {
  try {
    const value = localStorage.getItem(key);
    return value ? (JSON.parse(value) as T) : fallback;
  } catch {
    return fallback;
  }
}

export function StudioProvider({ children }: { children: ReactNode }) {
  const [page, setPage] = useState<PageId>(() => {
    const requested = new URLSearchParams(window.location.search).get("page");
    return (["annotate", "joints", "rules", "knowledge"] as PageId[]).includes(requested as PageId) ? requested as PageId : "annotate";
  });
  const [title, setTitle] = useState("开合跳");
  const [actionType, setActionType] = useState("jumping_jack");
  const [videoPath, setVideoPath] = useState<string | null>(null);
  const [videoUrl, setVideoUrl] = useState<string | null>(null);
  const [durationMs, setDurationMs] = useState(2800);
  const [clipRange, setClipRange] = useState<[number, number]>([0, 2800]);
  const [currentFrame, setCurrentFrame] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [frames, setFrames] = useState<PoseFrame[]>([]);
  const [features, setFeatures] = useState<FeatureRow[]>([]);
  const [phases, setPhases] = useState<Phase[]>([]);
  const [selectedPhaseId, setSelectedPhaseId] = useState<string | null>(null);
  const [rules, setRules] = useState<FeedbackRule[]>([]);
  const [selectedRuleId, setSelectedRuleId] = useState<string | null>(null);
  const [prompt, setPrompt] = useState(() => localStorage.getItem("studio.prompt") || DEFAULT_COACH_PROMPT);
  const [promptOptions, setPromptOptions] = useState<PromptOption[]>(() => readSaved("studio.promptOptions", DEFAULT_PROMPT_OPTIONS));
  const [visibleMetrics, setVisibleMetrics] = useState<string[]>([
    "mean_knee_angle_deg",
    "mean_hip_angle_deg",
    "mean_elbow_angle_deg",
    "trunk_forward_lean_deg",
  ]);
  const [analysis, setAnalysis] = useState<AnalysisStatus>(defaultStatus);
  const [analysisPayload, setAnalysisPayload] = useState<AnalysisPayload | null>(null);
  const [trimUndo, setTrimUndo] = useState<TrimSnapshot | null>(null);
  const [trimRunning, setTrimRunning] = useState(false);

  useEffect(() => localStorage.setItem("studio.phases", JSON.stringify(phases)), [phases]);
  useEffect(() => localStorage.setItem("studio.rules", JSON.stringify(rules)), [rules]);
  useEffect(() => localStorage.setItem("studio.prompt", prompt), [prompt]);
  useEffect(() => localStorage.setItem("studio.promptOptions", JSON.stringify(promptOptions)), [promptOptions]);

  const resetAnalysisData = () => {
    setPlaying(false);
    setCurrentFrame(0);
    setFrames([]);
    setFeatures([]);
    setPhases([]);
    setSelectedPhaseId(null);
    setRules([]);
    setSelectedRuleId(null);
    setAnalysis(defaultStatus);
    setAnalysisPayload(null);
    setTrimUndo(null);
  };

  const applyAnalysis = (payload: AnalysisPayload, sequencePath: string, analyzedVideoPath: string) => {
    const nextDuration = Math.round(payload.metadata.total_frames / Math.max(payload.metadata.fps, 1) * 1000);
    const normalizedPhases = normalizeNonOverlappingPhases(payload.template_phases, payload.sequence.length, nextDuration);
    setTitle(payload.metadata.title || title);
    setActionType(payload.metadata.action_type || actionType);
    setFrames(payload.sequence);
    setAnalysisPayload(payload);
    setFeatures(payload.feature_sequence_full_fps);
    setPhases(normalizedPhases);
    setCurrentFrame(normalizedPhases[0]?.peak_frame ?? 0);
    setSelectedPhaseId(normalizedPhases[0]?.id ?? null);
    setPlaying(false);
    setDurationMs(nextDuration);
    setClipRange([0, nextDuration]);
    setAnalysis({
      running: false,
      jobId: null,
      percent: 100,
      message: `分析完成 · ${payload.metadata.valid_frames}/${payload.metadata.total_frames} 帧有效`,
      error: null,
      sequencePath,
      analyzedVideoPath,
    });
  };

  const commitClip = async () => {
    const sourcePath = analysis.analyzedVideoPath || videoPath;
    if (!sourcePath || trimRunning || analysis.running) return;
    const [clipStartMs, clipEndMs] = clipRange;
    if (clipStartMs <= 0.5 && clipEndMs >= durationMs - 0.5) return;
    setPlaying(false);
    setTrimRunning(true);
    setAnalysis((status) => ({ ...status, message: "正在裁切视频与动作序列", error: null }));
    try {
      const trimmed = analysisPayload
        ? trimAnalysis(analysisPayload, phases, rules, currentFrame, clipStartMs, clipEndMs)
        : null;
      const result = await commitTrimMedia({
        videoPath: sourcePath,
        clipStartMs,
        clipEndMs,
        payload: trimmed?.payload ?? null,
      });
      setTrimUndo({
        videoPath,
        videoUrl,
        durationMs,
        clipRange,
        currentFrame,
        frames,
        features,
        phases,
        rules,
        selectedPhaseId,
        selectedRuleId,
        analysis,
        analysisPayload,
      });
      const nextDuration = trimmed?.durationMs ?? Math.max(1, Math.round(clipEndMs - clipStartMs));
      setVideoPath(result.videoPath);
      setVideoUrl(result.videoUrl);
      setDurationMs(nextDuration);
      setClipRange([0, nextDuration]);
      setCurrentFrame(trimmed?.currentFrame ?? 0);
      if (trimmed) {
        setFrames(trimmed.payload.sequence);
        setFeatures(trimmed.payload.feature_sequence_full_fps);
        setPhases(trimmed.phases);
        setRules(trimmed.rules);
        setSelectedPhaseId((selected) => trimmed.phases.some((phase) => phase.id === selected) ? selected : trimmed.phases[0]?.id ?? null);
        setSelectedRuleId((selected) => trimmed.rules.some((rule) => rule.id === selected) ? selected : null);
        setAnalysisPayload(trimmed.payload);
        setAnalysis((status) => ({
          ...status,
          sequencePath: result.sequencePath,
          analyzedVideoPath: result.videoPath,
          message: `裁切完成 · ${trimmed.payload.metadata.valid_frames}/${trimmed.payload.metadata.total_frames} 帧有效`,
          error: null,
        }));
      } else {
        setAnalysis({ ...defaultStatus, message: "视频已裁切，等待运行分析" });
      }
    } catch (error) {
      setAnalysis((status) => ({ ...status, message: "视频裁切失败", error: String(error) }));
    } finally {
      setTrimRunning(false);
    }
  };

  const undoClip = () => {
    if (!trimUndo || trimRunning) return;
    setPlaying(false);
    setVideoPath(trimUndo.videoPath);
    setVideoUrl(trimUndo.videoUrl);
    setDurationMs(trimUndo.durationMs);
    setClipRange(trimUndo.clipRange);
    setCurrentFrame(trimUndo.currentFrame);
    setFrames(trimUndo.frames);
    setFeatures(trimUndo.features);
    setPhases(trimUndo.phases);
    setRules(trimUndo.rules);
    setSelectedPhaseId(trimUndo.selectedPhaseId);
    setSelectedRuleId(trimUndo.selectedRuleId);
    setAnalysis(trimUndo.analysis);
    setAnalysisPayload(trimUndo.analysisPayload);
    setTrimUndo(null);
  };

  const removePhase = useCallback((phaseId: string) => {
    setPhases((items) => {
      const remaining = items.filter((phase) => phase.id !== phaseId);
      setSelectedPhaseId((selected) => selected === phaseId ? remaining[0]?.id ?? null : selected);
      return remaining;
    });
    setRules((items) => items.filter((rule) => rule.phase_id !== phaseId));
  }, []);

  const value = useMemo<StudioContextValue>(
    () => ({
      page, setPage, title, setTitle, actionType, setActionType, videoPath, setVideoPath, videoUrl, setVideoUrl,
      durationMs, setDurationMs, clipRange, setClipRange, currentFrame, setCurrentFrame, frames, features,
      playing, setPlaying,
      phases, setPhases, removePhase, selectedPhaseId, setSelectedPhaseId, rules, setRules, selectedRuleId, setSelectedRuleId,
      prompt, setPrompt, promptOptions, setPromptOptions, visibleMetrics, setVisibleMetrics, analysis, setAnalysis,
      resetAnalysisData, applyAnalysis,
      commitClip, undoClip, canUndoClip: trimUndo !== null, trimRunning,
    }),
    [page, title, actionType, videoPath, videoUrl, durationMs, clipRange, currentFrame, playing, frames, features, phases,
      selectedPhaseId, rules, selectedRuleId, prompt, promptOptions, visibleMetrics, analysis, analysisPayload, trimUndo, trimRunning],
  );

  return <StudioContext.Provider value={value}>{children}</StudioContext.Provider>;
}

export function useStudio() {
  const context = useContext(StudioContext);
  if (!context) throw new Error("useStudio must be used inside StudioProvider");
  return context;
}
