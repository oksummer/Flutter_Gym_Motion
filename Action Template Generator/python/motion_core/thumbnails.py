from __future__ import annotations

from pathlib import Path

import cv2


def generate_timeline_thumbnails(
    source_video: Path,
    output_dir: Path,
    count: int = 60,
    width: int = 160,
    height: int = 90,
) -> list[Path]:
    capture = cv2.VideoCapture(str(source_video))
    if not capture.isOpened():
        raise RuntimeError("无法打开视频以生成时间线缩略图")

    total_frames = max(int(capture.get(cv2.CAP_PROP_FRAME_COUNT)), 1)
    sample_count = max(1, min(int(count), total_frames, 120))
    output_dir.mkdir(parents=True, exist_ok=True)
    paths: list[Path] = []

    try:
        for index in range(sample_count):
            frame_index = round(index * (total_frames - 1) / max(sample_count - 1, 1))
            capture.set(cv2.CAP_PROP_POS_FRAMES, frame_index)
            ok, frame = capture.read()
            if not ok:
                continue

            source_height, source_width = frame.shape[:2]
            source_ratio = source_width / max(source_height, 1)
            target_ratio = width / height
            if source_ratio > target_ratio:
                crop_width = round(source_height * target_ratio)
                left = max((source_width - crop_width) // 2, 0)
                frame = frame[:, left : left + crop_width]
            else:
                crop_height = round(source_width / target_ratio)
                top = max((source_height - crop_height) // 2, 0)
                frame = frame[top : top + crop_height, :]

            thumbnail = cv2.resize(frame, (width, height), interpolation=cv2.INTER_AREA)
            path = output_dir / f"thumb_{index:03d}.jpg"
            if not cv2.imwrite(str(path), thumbnail, [cv2.IMWRITE_JPEG_QUALITY, 78]):
                raise RuntimeError(f"无法写入时间线缩略图：{path}")
            paths.append(path)
    finally:
        capture.release()

    if not paths:
        raise RuntimeError("视频没有可用于时间线预览的帧")
    return paths
