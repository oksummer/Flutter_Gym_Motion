import type { FeedbackRule, FeatureRow, Phase, Point3D, PoseFrame, PromptOption } from "../types";

export const REQUIRED_PROMPT = "根据输出的反馈，参考对应纠正方法和训练步骤对学生进行指导";

export const FEATURE_LABELS: Record<string, { label: string; unit: string; color: string }> = {
  mean_knee_angle_deg: { label: "平均膝关节角度", unit: "°", color: "#7f86ff" },
  mean_hip_angle_deg: { label: "平均髋关节角度", unit: "°", color: "#35d6a0" },
  mean_elbow_angle_deg: { label: "平均肘关节角度", unit: "°", color: "#f0b65a" },
  trunk_forward_lean_deg: { label: "身体前倾角", unit: "°", color: "#ff7168" },
  foot_width_norm: { label: "双脚间距", unit: "×", color: "#5ec9e6" },
  hand_width_norm: { label: "双手间距", unit: "×", color: "#b985f4" },
  shoulder_level_error_norm: { label: "肩线倾斜", unit: "×", color: "#e995bb" },
  leg_symmetry_error_norm: { label: "腿部对称误差", unit: "×", color: "#79b8ff" },
};

export const DEFAULT_PHASES: Phase[] = [
  { id: "ready_1", label: "准备", category: "ready", start_frame: 0, peak_frame: 4, end_frame: 10, peak_timestamp_ms: 133, source: "manual" },
  { id: "opening_1", label: "打开", category: "opening", start_frame: 11, peak_frame: 22, end_frame: 31, peak_timestamp_ms: 733, source: "auto", suggested_by: "foot_width_norm" },
  { id: "widest_1", label: "最大展开", category: "widest", start_frame: 32, peak_frame: 42, end_frame: 50, peak_timestamp_ms: 1400, source: "auto", suggested_by: "foot_width_norm" },
  { id: "closing_1", label: "回收", category: "closing", start_frame: 51, peak_frame: 63, end_frame: 73, peak_timestamp_ms: 2100, source: "auto" },
  { id: "finish_1", label: "结束", category: "finish", start_frame: 74, peak_frame: 80, end_frame: 83, peak_timestamp_ms: 2667, source: "manual" },
];

export const DEFAULT_RULES: FeedbackRule[] = [
  {
    id: "rule_knee_depth",
    name: "膝关节屈曲不足",
    enabled: true,
    metric: "mean_knee_angle_deg",
    scope: "phase",
    phase_id: "widest_1",
    keyframe_id: null,
    window_frames: 0,
    operator: "gt",
    threshold: 95,
    severity: "medium",
    message: "下蹲深度不够，请继续降低重心。",
    detail: "在最大展开阶段主动屈膝并降低髋部，保持双膝方向与脚尖一致。",
    correction: "通过主动屈膝和髋部下沉增加动作幅度，同时保持膝关节方向与脚尖一致，避免膝关节内扣。",
    training: "准备时收紧核心。展开时主动屈膝，让髋部垂直下沉；落地后平稳回收并连续重复。",
  },
  {
    id: "rule_foot_width",
    name: "双脚展开不足",
    enabled: true,
    metric: "foot_width_norm",
    scope: "phase",
    phase_id: "widest_1",
    keyframe_id: null,
    window_frames: 0,
    operator: "lt",
    threshold: 1.65,
    severity: "high",
    message: "双脚展开幅度不足，请扩大落脚宽度。",
    detail: "脚掌向身体两侧主动外移，脚尖保持向前并轻柔落地。",
    correction: "扩大落脚宽度，保持双侧幅度一致，避免脚尖外旋。",
    training: "慢速完成打开和回收，使用地面标记校准两脚落点。",
  },
  {
    id: "rule_trunk_lean",
    name: "躯干前倾过大",
    enabled: true,
    metric: "trunk_forward_lean_deg",
    scope: "phase",
    phase_id: "widest_1",
    keyframe_id: null,
    window_frames: 0,
    operator: "gt",
    threshold: 18,
    severity: "high",
    message: "身体前倾过大，请收紧核心并抬起胸口。",
    detail: "动作过程中维持躯干直立，视线保持水平。",
    correction: "通过核心收紧和胸椎伸展维持躯干稳定。",
    training: "靠墙完成慢速开合跳分解练习，减少躯干前后晃动。",
  },
  {
    id: "rule_knee_sync",
    name: "左右膝不同步",
    enabled: true,
    metric: "leg_symmetry_error_norm",
    scope: "action",
    phase_id: null,
    keyframe_id: null,
    window_frames: 0,
    operator: "gt",
    threshold: 0.18,
    severity: "medium",
    message: "双腿发力不同步，请保持左右同时屈伸。",
    detail: "打开和回收时让左右膝关节同时启动、同时到位。",
    correction: "降低动作速度，建立双侧同步屈伸节奏。",
    training: "先做无跳跃的双侧外展练习，再逐步加入连续跳跃。",
  },
  {
    id: "rule_shoulder_level",
    name: "肩线倾斜",
    enabled: true,
    metric: "shoulder_level_error_norm",
    scope: "action",
    phase_id: null,
    keyframe_id: null,
    window_frames: 0,
    operator: "gt",
    threshold: 0.12,
    severity: "low",
    message: "肩线倾斜，请保持躯干居中。",
    detail: "双臂同步抬起，避免单侧肩部提前耸起。",
    correction: "",
    training: "",
  },
];

export const DEFAULT_PROMPT_OPTIONS: PromptOption[] = [
  { id: "priority", title: "优先级策略", content: "优先处理严重程度较高且证据充分的反馈规则。", enabled: true },
  { id: "count", title: "输出数量", content: "输出保持简洁，最多提供两项纠错建议。", enabled: true },
  { id: "cue", title: "训练口令", content: "每项建议附带一句可以直接执行的训练口令。", enabled: true },
];

export const DEFAULT_COACH_PROMPT = `你是一名专业、耐心的动作纠错教练。请结合当前动作阶段、匹配分数、实际特征值和已触发的反馈规则，为学生提供清晰、简短且可以立即执行的建议。\n\n${REQUIRED_PROMPT}\n\n不要推测未触发的错误，不要重复含义相同的建议。`;

const basePoints: Point3D[] = Array.from({ length: 33 }, () => ({ x: 0, y: 0, z: 0, visibility: 1 }));

function makePose(frame: number): PoseFrame {
  const phase = (frame / 84) * Math.PI * 4;
  const spread = Math.max(0, Math.sin(phase));
  const points = basePoints.map((point) => ({ ...point }));
  const set = (index: number, x: number, y: number, z = 0) => {
    points[index] = { x, y, z, visibility: 1 };
  };
  set(0, 0, 1.68); set(1, -0.03, 1.72); set(2, -0.06, 1.72); set(3, -0.09, 1.71);
  set(4, 0.03, 1.72); set(5, 0.06, 1.72); set(6, 0.09, 1.71); set(7, -0.12, 1.68); set(8, 0.12, 1.68);
  set(9, -0.04, 1.61); set(10, 0.04, 1.61);
  set(11, -0.22, 1.48); set(12, 0.22, 1.48);
  set(13, -0.28 - spread * 0.25, 1.18 + spread * 0.27); set(14, 0.28 + spread * 0.25, 1.18 + spread * 0.27);
  set(15, -0.3 - spread * 0.38, 0.88 + spread * 0.62); set(16, 0.3 + spread * 0.38, 0.88 + spread * 0.62);
  set(17, points[15].x - 0.03, points[15].y); set(18, points[16].x + 0.03, points[16].y);
  set(19, points[15].x - 0.02, points[15].y + 0.02); set(20, points[16].x + 0.02, points[16].y + 0.02);
  set(21, points[15].x, points[15].y - 0.03); set(22, points[16].x, points[16].y - 0.03);
  set(23, -0.15, 0.86); set(24, 0.15, 0.86);
  set(25, -0.15 - spread * 0.13, 0.44); set(26, 0.15 + spread * 0.13, 0.44);
  set(27, -0.15 - spread * 0.34, 0.02); set(28, 0.15 + spread * 0.34, 0.02);
  set(29, points[27].x - 0.03, -0.01); set(30, points[28].x + 0.03, -0.01);
  set(31, points[27].x - 0.06, 0.01); set(32, points[28].x + 0.06, 0.01);
  return { frame_index: frame, timestamp_ms: Math.round(frame / 30 * 1000), detection_valid: true, keypoints: points, world_keypoints: points };
}

export const SAMPLE_FRAMES = Array.from({ length: 84 }, (_, index) => makePose(index));
export const SAMPLE_FEATURES: FeatureRow[] = SAMPLE_FRAMES.map((frame) => {
  const wave = Math.max(0, Math.sin((frame.frame_index / 84) * Math.PI * 4));
  return {
    frame_index: frame.frame_index,
    timestamp_ms: frame.timestamp_ms,
    mean_knee_angle_deg: 174 - wave * 70,
    mean_hip_angle_deg: 170 - wave * 48,
    mean_elbow_angle_deg: 168 - wave * 18,
    trunk_forward_lean_deg: 6 + wave * 8,
    foot_width_norm: 0.8 + wave * 1.25,
    hand_width_norm: 1.2 + wave * 1.8,
    shoulder_level_error_norm: 0.025 + wave * 0.015,
    leg_symmetry_error_norm: 0.03 + wave * 0.02,
  };
});
