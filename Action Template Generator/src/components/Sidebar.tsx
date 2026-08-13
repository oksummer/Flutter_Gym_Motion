import { Activity, BookOpenText, CheckSquare, CircleCheck, FileVideo2, Flag, ScanLine } from "lucide-react";
import { useStudio } from "../state/StudioContext";
import type { PageId } from "../types";

const pages: { id: PageId; label: string; icon: typeof Flag }[] = [
  { id: "annotate", label: "动作标注", icon: Flag },
  { id: "joints", label: "关节状态", icon: Activity },
  { id: "rules", label: "反馈规则", icon: CheckSquare },
  { id: "knowledge", label: "纠错知识库", icon: BookOpenText },
];

export function Sidebar() {
  const { page, setPage, frames, phases, rules, videoPath } = useStudio();
  return (
    <aside className="sidebar">
      <div className="brand"><div className="brand-mark"><ScanLine size={18} /></div><div><strong>动作模板工作室</strong><span>专业教练版 · 第二版</span></div></div>
      <nav>
        {pages.map(({ id, label, icon: Icon }) => <button key={id} className={page === id ? "active" : ""} onClick={() => setPage(id)}><Icon size={17} /><span>{label}</span><b>{id === "annotate" ? phases.length : id === "joints" ? frames.length : id === "rules" ? rules.length : ""}</b></button>)}
      </nav>
      <div className="bundle-status">
        <h3>动作模板包</h3>
        <p><CircleCheck size={14} />标准动作视频<span>{videoPath ? "就绪" : "待导入"}</span></p>
        <p><CircleCheck size={14} />标准动作序列<span>{frames.length} 帧</span></p>
        <p><CircleCheck size={14} />动作提示规则<span>{rules.length} 条</span></p>
        <p><CircleCheck size={14} />动作纠正提示词<span>已配置</span></p>
      </div>
      <div className="sidebar-version"><FileVideo2 size={14} /><span>motion_bundle.coach.v2</span></div>
    </aside>
  );
}
