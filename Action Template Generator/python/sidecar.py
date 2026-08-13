from __future__ import annotations

import argparse
import json
import sys
import traceback
from pathlib import Path
from typing import Any

from motion_core.analyzer import analyze_video
from motion_core.thumbnails import generate_timeline_thumbnails


def emit(event: dict[str, Any]) -> None:
    print(json.dumps(event, ensure_ascii=False, separators=(",", ":")), flush=True)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Motion Template Studio JSON Lines sidecar")
    subparsers = parser.add_subparsers(dest="command", required=True)
    analyze = subparsers.add_parser("analyze")
    analyze.add_argument("--input", required=True, type=Path)
    analyze.add_argument("--model", required=True, type=Path)
    analyze.add_argument("--output", required=True, type=Path)
    analyze.add_argument("--title", default="")
    analyze.add_argument("--action-type", default="")
    analyze.add_argument("--clip-start-ms", type=int, default=0)
    analyze.add_argument("--clip-end-ms", type=int)
    thumbnails = subparsers.add_parser("thumbnails")
    thumbnails.add_argument("--input", required=True, type=Path)
    thumbnails.add_argument("--output", required=True, type=Path)
    thumbnails.add_argument("--count", type=int, default=60)
    return parser


def main() -> int:
    args = build_parser().parse_args()
    try:
        if args.command == "analyze":
            emit({"type": "started", "message": "Python 分析进程已启动"})
            result_path, video_path = analyze_video(
                source_video=args.input.resolve(),
                model_path=args.model.resolve(),
                output_dir=args.output.resolve(),
                title=args.title,
                action_type=args.action_type,
                clip_start_ms=args.clip_start_ms,
                clip_end_ms=args.clip_end_ms,
                emit=emit,
            )
            emit(
                {
                    "type": "completed",
                    "percent": 100,
                    "message": "分析完成",
                    "result_path": str(result_path),
                    "video_path": str(video_path),
                }
            )
        elif args.command == "thumbnails":
            paths = generate_timeline_thumbnails(
                source_video=args.input.resolve(),
                output_dir=args.output.resolve(),
                count=args.count,
            )
            emit({"type": "completed", "paths": [str(path) for path in paths]})
        return 0
    except KeyboardInterrupt:
        emit({"type": "cancelled", "message": "分析已取消"})
        return 130
    except Exception as error:
        emit(
            {
                "type": "error",
                "message": str(error),
                "detail": traceback.format_exc(limit=8),
            }
        )
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
