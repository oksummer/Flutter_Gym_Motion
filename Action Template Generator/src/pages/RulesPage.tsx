import { Check, Plus, Search, Trash2 } from "lucide-react";
import { useMemo, useState } from "react";
import { FEATURE_LABELS } from "../data/defaults";
import { PaneResizer, storedPaneSize } from "../components/PaneResizer";
import { useStudio } from "../state/StudioContext";
import type { FeedbackRule, RuleScope, Severity } from "../types";

const severityLabel: Record<Severity, string> = { high: "较高", medium: "中等", low: "较低" };
const scopeLabel: Record<RuleScope, string> = { action: "整个动作", phase: "动作阶段", keyframe: "标准帧" };
const operatorLabel: Record<FeedbackRule["operator"], string> = { gt: "大于", gte: "大于等于", lt: "小于", lte: "小于等于", abs_diff_gt: "与标准值偏差大于" };

export function RulesPage() {
  const { phases, rules, setRules, selectedRuleId, setSelectedRuleId } = useStudio();
  const [query, setQuery] = useState("");
  const [editorWidth, setEditorWidth] = useState(() => storedPaneSize("studio.rulesEditorWidth", 390));
  const selected = rules.find((rule) => rule.id === selectedRuleId) || rules[0];
  const selectedPhase = phases.find((phase) => phase.id === selected?.phase_id);
  const selectedPhaseKeyframes = selectedPhase?.keyframes ?? [];
  const update = (values: Partial<FeedbackRule>) => selected && setRules((items) => items.map((rule) => rule.id === selected.id ? { ...rule, ...values } : rule));
  const filtered = useMemo(() => rules.filter((rule) => `${rule.name}${rule.message}`.includes(query)), [query, rules]);
  const grouped = useMemo(() => phases.map((phase) => ({ phase, rules: filtered.filter((rule) => rule.phase_id === phase.id) })).filter((group) => group.rules.length), [filtered, phases]);
  const globalRules = filtered.filter((rule) => rule.scope === "action");

  const addRule = () => {
    const id = `rule_${Date.now()}`;
    const firstPhase = phases[0];
    const rule: FeedbackRule = {
      id,
      name: "新反馈规则",
      enabled: true,
      metric: "mean_knee_angle_deg",
      scope: firstPhase ? "phase" : "action",
      phase_id: firstPhase?.id ?? null,
      keyframe_id: null,
      window_frames: 2,
      operator: "gt",
      threshold: 90,
      severity: "medium",
      message: "请输入即时反馈。",
      detail: "请输入详细反馈说明。",
      correction: "",
      training: "",
    };
    setRules((items) => [...items, rule]);
    setSelectedRuleId(id);
  };

  const changeScope = (scope: RuleScope) => {
    if (scope === "action") {
      update({ scope, phase_id: null, keyframe_id: null, window_frames: 0 });
      return;
    }
    const phase = selectedPhase ?? phases[0];
    if (!phase) {
      update({ scope: "action", phase_id: null, keyframe_id: null, window_frames: 0 });
      return;
    }
    if (scope === "phase") {
      update({ scope, phase_id: phase.id, keyframe_id: null, window_frames: 0 });
      return;
    }
    update({
      scope,
      phase_id: phase.id,
      keyframe_id: phase.keyframes?.[0]?.id ?? null,
      window_frames: Math.max(selected?.window_frames ?? 2, 1),
    });
  };

  const changePhase = (phaseId: string) => {
    const phase = phases.find((item) => item.id === phaseId);
    update({
      phase_id: phaseId,
      keyframe_id: selected?.scope === "keyframe" ? phase?.keyframes?.[0]?.id ?? null : null,
    });
  };

  const targetLabel = (rule: FeedbackRule) => {
    if (rule.scope === "action") return "整个动作";
    const phase = phases.find((item) => item.id === rule.phase_id);
    if (rule.scope === "phase") return phase?.label ?? "未定义阶段";
    const keyframe = phase?.keyframes?.find((item) => item.id === rule.keyframe_id);
    return `${phase?.label ?? "未定义阶段"} · ${keyframe?.label ?? "未定义标准帧"}`;
  };

  const ruleRow = (rule: FeedbackRule) => <button key={rule.id} className={`rule-row ${selected?.id === rule.id ? "selected" : ""}`} onClick={() => setSelectedRuleId(rule.id)}><span className={`toggle ${rule.enabled ? "on" : ""}`} onClick={(event) => { event.stopPropagation(); setRules((items) => items.map((item) => item.id === rule.id ? { ...item, enabled: !item.enabled } : item)); }}><i /></span><span className="rule-name"><strong>{rule.name}</strong><small>{FEATURE_LABELS[rule.metric]?.label || rule.metric} {operatorLabel[rule.operator]} {rule.threshold}</small></span><span className="rule-message"><small>{scopeLabel[rule.scope]} · {targetLabel(rule)}</small>{rule.message}</span><i className={`severity ${rule.severity}`}>{severityLabel[rule.severity]}</i></button>;

  return (
    <main className="workspace rules-workspace" style={{ gridTemplateColumns: `minmax(560px, 1fr) 7px clamp(320px, ${editorWidth}px, calc(100% - 567px))` }}>
      <section className="rules-content">
        <div className="page-heading"><div><h1>反馈规则</h1><p>将阶段、标准帧、特征条件和即时建议整理成可执行规则</p></div><div className="page-actions"><label className="search-box"><Search size={14} /><input placeholder="搜索反馈规则" value={query} onChange={(event) => setQuery(event.target.value)} /></label><button className="primary" onClick={addRule}><Plus size={14} />新增规则</button></div></div>
        <div className="stats-row"><div><b>{rules.length}</b><span>全部规则</span></div><div><b className="green">{rules.filter((rule) => rule.enabled).length}</b><span>已启用</span></div><div><b className="muted">{rules.filter((rule) => !rule.enabled).length}</b><span>已停用</span></div><div><b className="coral">{rules.filter((rule) => rule.severity === "high").length}</b><span>较高严重度</span></div></div>
        <div className="rules-list">{grouped.map(({ phase, rules: phaseRules }) => <section key={phase.id}><header><span>{phase.label}</span><small>{phase.start_frame} - {phase.end_frame} 帧</small></header>{phaseRules.map(ruleRow)}</section>)}{globalRules.length ? <section><header><span>全局规则</span><small>整个动作序列</small></header>{globalRules.map(ruleRow)}</section> : null}</div>
      </section>
      <PaneResizer orientation="vertical" value={editorWidth} defaultValue={390} minimum={320} maximum={(handle) => (handle.parentElement?.clientWidth ?? window.innerWidth) - 567} direction={-1} storageKey="studio.rulesEditorWidth" label="调整规则编辑器宽度" onChange={setEditorWidth} />
      <aside className="inspector rule-editor">
        <div className="inspector-heading"><div><h1>规则编辑器</h1><p>修改当前选中规则</p></div>{selected ? <span className="saved-indicator"><Check size={13} />自动保存</span> : null}</div>
        {selected ? <div className="form-stack">
          <label>规则名称<input value={selected.name} onChange={(event) => update({ name: event.target.value })} /></label>
          <label>作用范围<select value={selected.scope} onChange={(event) => changeScope(event.target.value as RuleScope)}><option value="action">整个动作</option><option value="phase">动作阶段</option><option value="keyframe" disabled={!phases.some((phase) => phase.keyframes?.length)}>阶段标准帧</option></select></label>
          {selected.scope !== "action" ? <label>应用阶段<select value={selected.phase_id ?? ""} onChange={(event) => changePhase(event.target.value)}>{phases.map((phase) => <option key={phase.id} value={phase.id}>{phase.label}</option>)}</select></label> : null}
          {selected.scope === "keyframe" ? <div className="field-grid"><label>目标标准帧<select value={selected.keyframe_id ?? ""} onChange={(event) => update({ keyframe_id: event.target.value })}>{selectedPhaseKeyframes.map((keyframe) => <option key={keyframe.id} value={keyframe.id}>{keyframe.label}{keyframe.primary ? " · 阶段锚点" : ""}</option>)}</select></label><label>容错窗口（±帧）<input type="number" min={0} max={12} value={selected.window_frames} onChange={(event) => update({ window_frames: Math.max(0, Math.min(12, Number(event.target.value))) })} /></label></div> : null}
          <div className="rule-target-summary"><span>当前映射</span><strong>{targetLabel(selected)}</strong>{selected.scope === "keyframe" ? <small>DTW 对齐到目标标准帧前后 ±{selected.window_frames} 帧时执行</small> : null}</div>
          <label>检测特征<select value={selected.metric} onChange={(event) => update({ metric: event.target.value })}>{Object.entries(FEATURE_LABELS).map(([id, item]) => <option key={id} value={id}>{item.label}</option>)}</select></label>
          <div className="field-grid"><label>比较方式<select value={selected.operator} onChange={(event) => update({ operator: event.target.value as FeedbackRule["operator"] })}>{Object.entries(operatorLabel).map(([id, label]) => <option key={id} value={id}>{label}</option>)}</select></label><label>阈值<input type="number" step="0.01" value={selected.threshold} onChange={(event) => update({ threshold: Number(event.target.value) })} /></label></div>
          <label>严重程度<select value={selected.severity} onChange={(event) => update({ severity: event.target.value as Severity })}><option value="high">较高</option><option value="medium">中等</option><option value="low">较低</option></select></label>
          <label>即时反馈<textarea rows={3} value={selected.message} onChange={(event) => update({ message: event.target.value })} /></label>
          <label>详细反馈<textarea rows={5} value={selected.detail} onChange={(event) => update({ detail: event.target.value })} /></label>
          <div className="rule-preview"><span>触发预览</span><p>{selected.message}</p></div>
          <button className="danger ghost" onClick={() => { setRules((items) => items.filter((rule) => rule.id !== selected.id)); setSelectedRuleId(null); }}><Trash2 size={14} />删除规则</button>
        </div> : <div className="empty-state">请选择一条反馈规则</div>}
      </aside>
    </main>
  );
}
