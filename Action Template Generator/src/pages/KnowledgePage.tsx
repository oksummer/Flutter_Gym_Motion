import { BookOpen, Check, ChevronDown, FileDown, FileUp, GripVertical, Pencil, Plus, Search, Trash2 } from "lucide-react";
import { useMemo, useState } from "react";
import { REQUIRED_PROMPT } from "../data/defaults";
import { PaneResizer, storedPaneSize } from "../components/PaneResizer";
import { useAnimatedReorder } from "../hooks/useAnimatedReorder";
import { useStudio } from "../state/StudioContext";
import type { FeedbackRule, PromptOption, Severity } from "../types";

const severityLabel: Record<Severity, string> = { high: "较高", medium: "中等", low: "较低" };

export function KnowledgePage() {
  const { rules, setRules, selectedRuleId, setSelectedRuleId, prompt, setPrompt, promptOptions, setPromptOptions } = useStudio();
  const [query, setQuery] = useState("");
  const [editingOptions, setEditingOptions] = useState(false);
  const [promptWidth, setPromptWidth] = useState(() => storedPaneSize("studio.knowledgePromptWidth", 440));
  const selected = rules.find((rule) => rule.id === selectedRuleId) || rules[0];
  const updateRule = (values: Partial<FeedbackRule>) => selected && setRules((items) => items.map((rule) => rule.id === selected.id ? { ...rule, ...values } : rule));
  const filtered = useMemo(() => rules.filter((rule) => `${rule.name}${rule.correction}${rule.training}`.includes(query)), [query, rules]);
  const linked = rules.filter((rule) => rule.correction.trim() && rule.training.trim()).length;
  const updateOption = (id: string, values: Partial<PromptOption>) => setPromptOptions((items) => items.map((item) => item.id === id ? { ...item, ...values } : item));
  const addOption = () => setPromptOptions((items) => [...items, { id: `option_${Date.now()}`, title: "新优化选项", content: "请输入需要附加的提示词内容。", enabled: true }]);
  const reorderOption = (source: string, target: string) => {
    if (source === target) return;
    setPromptOptions((items) => {
      const sourceIndex = items.findIndex((item) => item.id === source);
      const targetIndex = items.findIndex((item) => item.id === target);
      if (sourceIndex < 0 || targetIndex < 0) return items;
      const next = [...items];
      const [moved] = next.splice(sourceIndex, 1);
      next.splice(targetIndex, 0, moved);
      return next;
    });
  };
  const optionIds = promptOptions.map((option) => option.id);
  const { containerRef: promptOptionsRef, draggingId: draggingOption, startReorder } = useAnimatedReorder(optionIds, reorderOption);
  const savePreset = () => localStorage.setItem("studio.promptPreset", JSON.stringify({ prompt, promptOptions }));
  const loadPreset = () => {
    try { const value = JSON.parse(localStorage.getItem("studio.promptPreset") || "null") as { prompt: string; promptOptions: PromptOption[] } | null; if (value) { setPrompt(value.prompt); setPromptOptions(value.promptOptions); } } catch { /* Ignore malformed local preset. */ }
  };
  return (
    <main className="workspace knowledge-workspace" style={{ gridTemplateColumns: `minmax(680px, 1fr) 7px clamp(360px, ${promptWidth}px, calc(100% - 687px))` }}>
      <section className="knowledge-main">
        <div className="page-heading"><div><h1>纠错知识库</h1><p>反馈规则与纠正方法一一对应</p></div><label className="search-box wide"><Search size={14} /><input placeholder="搜索规则或纠正方法" value={query} onChange={(event) => setQuery(event.target.value)} /></label></div>
        <div className="stats-row"><div><b>{rules.length}</b><span>反馈规则</span></div><div><b className="green">{linked}</b><span>已关联</span></div><div><b className="coral">{rules.length - linked}</b><span>待配置</span></div><div><b className="violet">{rules.length}</b><span>纠正方法</span></div></div>
        <div className="mapping-table">
          <div className="mapping-head"><span>反馈规则</span><span>严重程度</span><span>纠正方法</span><span>训练步骤</span><span>状态</span></div>
          {filtered.map((rule) => <button key={rule.id} className={rule.id === selected?.id ? "selected" : ""} onClick={() => setSelectedRuleId(rule.id)}><span><strong>{rule.name}</strong><small>{rule.scope === "action" ? "全局规则" : rule.scope === "keyframe" ? "标准帧规则" : "阶段规则"}</small></span><span><i className={`severity ${rule.severity}`}>{severityLabel[rule.severity]}</i></span><span><strong>{rule.correction ? rule.correction.slice(0, 16) : "尚未配置"}</strong><small>技术动作纠正</small></span><span className="line-clamp">{rule.training || "尚未配置具体训练步骤"}</span><span><i className={`link-state ${rule.correction && rule.training ? "linked" : "pending"}`}>{rule.correction && rule.training ? "已关联" : "待关联"}</i></span></button>)}
        </div>
        {selected ? <div className="correction-editor"><header><h2>编辑选中的纠错内容</h2><span>对应规则：{selected.name} · 严重程度：{severityLabel[selected.severity]}</span></header><div><label><span>纠正方法</span><small>{selected.correction.length} 字</small><textarea value={selected.correction} onChange={(event) => updateRule({ correction: event.target.value })} /></label><label><span>训练步骤</span><small>{selected.training.length} 字</small><textarea value={selected.training} onChange={(event) => updateRule({ training: event.target.value })} /></label></div></div> : null}
      </section>
      <PaneResizer orientation="vertical" value={promptWidth} defaultValue={440} minimum={360} maximum={(handle) => (handle.parentElement?.clientWidth ?? window.innerWidth) - 687} direction={-1} storageKey="studio.knowledgePromptWidth" label="调整智能纠错提示词区域宽度" onChange={setPromptWidth} />
      <aside className="prompt-panel">
        <div className="prompt-heading"><div><h1>智能纠错提示词</h1><p>定义智能助手如何结合反馈规则和纠错知识进行指导</p></div><BookOpen size={17} /></div>
        <div className="preset-bar"><label>提示词预设<ChevronDown size={13} /></label><button onClick={loadPreset}><FileDown size={13} />加载预设</button><button onClick={savePreset}><FileUp size={13} />保存预设</button></div>
        <section className="prompt-editor"><header><span>提示词正文</span><small>{prompt.length} 字</small></header><textarea value={prompt} onChange={(event) => setPrompt(event.target.value)} /><div className={`required-prompt ${prompt.includes(REQUIRED_PROMPT) ? "valid" : "invalid"}`}><Check size={14} /><span>{REQUIRED_PROMPT}</span></div></section>
        <div className="options-heading"><div><strong>提示词优化选项</strong><small>拖动调整应用顺序</small></div><div><button onClick={addOption}><Plus size={13} />新增条目</button><button className={editingOptions ? "active" : ""} onClick={() => setEditingOptions((value) => !value)}><Pencil size={13} />编辑</button></div></div>
        <div className="prompt-options" ref={promptOptionsRef}>{promptOptions.map((option) => <article key={option.id} data-reorder-id={option.id} className={`prompt-option-card ${draggingOption === option.id ? "is-dragging" : ""}`}><button className="option-grip" type="button" title="拖动排序" aria-label={`拖动${option.title}排序`} onPointerDown={(event) => startReorder(event, option.id)}><GripVertical size={15} /></button><div><label><input value={option.title} readOnly={!editingOptions} onChange={(event) => updateOption(option.id, { title: event.target.value })} /><Pencil size={11} /></label><textarea value={option.content} readOnly={!editingOptions} onChange={(event) => updateOption(option.id, { content: event.target.value })} /></div><span className={`toggle ${option.enabled ? "on" : ""}`} onClick={() => updateOption(option.id, { enabled: !option.enabled })}><i /></span><button title="删除条目" disabled={!editingOptions} onClick={() => setPromptOptions((items) => items.filter((item) => item.id !== option.id))}><Trash2 size={13} /></button></article>)}</div>
        <div className="prompt-footer"><span><Check size={13} />修改已自动保存</span></div>
      </aside>
    </main>
  );
}
