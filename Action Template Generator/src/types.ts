export type PageId = "annotate" | "joints" | "rules" | "knowledge";

export type Point3D = {
  x: number;
  y: number;
  z: number;
  visibility?: number;
  presence?: number;
};

export type PoseFrame = {
  frame_index: number;
  source_frame_index?: number;
  timestamp_ms: number;
  detection_valid: boolean;
  pose_confidence?: number;
  reliable_keypoint_count?: number;
  recovered?: boolean;
  recovery_method?: "image_retry" | "rotation_retry_90" | "rotation_retry_180" | "rotation_retry_270";
  initial_pose_confidence?: number;
  initial_keypoints?: Point3D[];
  initial_world_keypoints?: Point3D[];
  keypoints: Point3D[];
  world_keypoints: Point3D[];
};

export type FeatureRow = Record<string, number> & {
  frame_index: number;
  timestamp_ms: number;
};

export type PhaseKeyframe = {
  id: string;
  label: string;
  frame: number;
  timestamp_ms: number;
  primary?: boolean;
};

export type Phase = {
  id: string;
  label: string;
  category: string;
  start_frame: number;
  peak_frame: number;
  end_frame: number;
  peak_timestamp_ms: number;
  suggested_by?: string;
  standard_value?: number;
  keyframes?: PhaseKeyframe[];
  source: "auto" | "manual";
};

export type Severity = "low" | "medium" | "high";
export type RuleScope = "action" | "phase" | "keyframe";

export type FeedbackRule = {
  id: string;
  name: string;
  enabled: boolean;
  metric: string;
  scope: RuleScope;
  phase_id: string | null;
  keyframe_id: string | null;
  window_frames: number;
  operator: "gt" | "gte" | "lt" | "lte" | "abs_diff_gt";
  threshold: number;
  severity: Severity;
  message: string;
  detail: string;
  correction: string;
  training: string;
};

export type PromptOption = {
  id: string;
  title: string;
  content: string;
  enabled: boolean;
};

export type AnalysisPayload = {
  schema: "motion_bundle.coach.v2";
  metadata: {
    title: string;
    action_type: string;
    fps: number;
    total_frames: number;
    valid_frames: number;
    [key: string]: unknown;
  };
  sequence: PoseFrame[];
  feature_sequence: FeatureRow[];
  feature_sequence_full_fps: FeatureRow[];
  template_phases: Phase[];
  quality_report: Record<string, unknown>;
};

export type AnalysisEvent = {
  type: "started" | "metadata" | "progress" | "completed" | "error" | "cancelled" | "process-exited" | "log";
  jobId: string;
  message?: string;
  percent?: number;
  result_path?: string;
  video_path?: string;
  [key: string]: unknown;
};

export type ProjectDocument = {
  schema: "motion_project.coach.v1";
  savedAt: string;
  title: string;
  actionType: string;
  durationMs: number;
  clipRange: [number, number];
  currentFrame: number;
  page: PageId;
  selectedPhaseId: string | null;
  selectedRuleId: string | null;
  phases: Phase[];
  rules: FeedbackRule[];
  prompt: string;
  promptOptions: PromptOption[];
  visibleMetrics: string[];
  analysisCompleted: boolean;
  timelineHeight: number;
};

export type LoadedProject = {
  projectPath: string;
  videoPath: string;
  sequencePath: string | null;
  document: ProjectDocument;
  analysisPayload: AnalysisPayload | null;
};
