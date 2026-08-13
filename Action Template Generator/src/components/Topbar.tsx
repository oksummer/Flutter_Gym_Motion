import { Check, CircleAlert, CircleDot, Download, FolderOpen, LoaderCircle, Maximize2, Minus, Play, Save, Square, Upload, X } from "lucide-react";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { isTauri } from "../services/desktop";
import { useStudio } from "../state/StudioContext";
import type { ProjectSaveState } from "../App";

export function Topbar({ onOpen, onOpenProject, onSaveProject, onAnalyze, onCancel, onExport, projectPath, projectSaveState }: { onOpen: () => void; onOpenProject: () => void; onSaveProject: () => void; onAnalyze: () => void; onCancel: () => void; onExport: () => void; projectPath: string | null; projectSaveState: ProjectSaveState }) {
  const { analysis, videoPath } = useStudio();
  const windowAction = async (action: "minimize" | "toggleMaximize" | "close") => {
    if (!isTauri()) return;
    await getCurrentWindow()[action]();
  };
  return (
    <header className="topbar" data-tauri-drag-region onMouseDown={(event) => {
      if (event.button !== 0 || !isTauri() || (event.target as HTMLElement).closest("button, input, select, textarea")) return;
      void getCurrentWindow().startDragging();
    }} onDoubleClick={(event) => {
      if (!isTauri() || (event.target as HTMLElement).closest("button")) return;
      void getCurrentWindow().toggleMaximize();
    }}>
      <div className="topbar-context" data-tauri-drag-region><span className="status-dot" />{analysis.message}</div>
      <div className="topbar-actions">
        <button onClick={onOpenProject}><FolderOpen size={14} />打开工程</button>
        <button onClick={onSaveProject} disabled={!videoPath}><Save size={14} />保存工程</button>
        <span className={`project-save-indicator ${projectSaveState}`} title={projectPath ?? "尚未创建工程文件"}>{projectSaveState === "saving" ? <LoaderCircle size={12} className="spin" /> : projectSaveState === "saved" ? <Check size={12} /> : projectSaveState === "error" ? <CircleAlert size={12} /> : <CircleDot size={12} />}{projectSaveState === "saving" ? "正在保存" : projectSaveState === "saved" ? "已自动保存" : projectSaveState === "dirty" ? "等待保存" : projectSaveState === "error" ? "保存失败" : "工程未保存"}</span>
        <button onClick={onOpen}><Upload size={14} />导入视频</button>
        {analysis.running ? <button className="danger" onClick={onCancel}><Square size={13} />停止分析</button> : <button onClick={onAnalyze} disabled={!videoPath}><Play size={13} />运行分析</button>}
        <button className="primary" onClick={onExport} disabled={!analysis.sequencePath}><Download size={14} />导出模板</button>
        {analysis.running ? <span className="progress-pill"><LoaderCircle size={13} className="spin" />{Math.round(analysis.percent)}%</span> : null}
      </div>
      <div className="window-actions">
        <button title="最小化" onClick={() => void windowAction("minimize")}><Minus size={13} /></button>
        <button title="最大化" onClick={() => void windowAction("toggleMaximize")}><Maximize2 size={12} /></button>
        <button title="关闭" onClick={() => void windowAction("close")}><X size={14} /></button>
      </div>
    </header>
  );
}
