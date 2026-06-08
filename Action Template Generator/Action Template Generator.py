import json
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

import cv2
import mediapipe as mp
from mediapipe.tasks import python
from mediapipe.tasks.python import vision
from matplotlib.backends.backend_qtagg import FigureCanvasQTAgg
from matplotlib.figure import Figure
from PySide6.QtCore import QObject, Qt, QThread, QTimer, Signal
from PySide6.QtGui import QCloseEvent, QFont, QImage, QPixmap
from PySide6.QtWidgets import (
    QApplication,
    QFileDialog,
    QFormLayout,
    QFrame,
    QGroupBox,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QMainWindow,
    QMessageBox,
    QPlainTextEdit,
    QProgressBar,
    QPushButton,
    QSizePolicy,
    QSlider,
    QSplitter,
    QStatusBar,
    QTabWidget,
    QTextEdit,
    QVBoxLayout,
    QWidget,
)


SCRIPT_DIR = Path(__file__).resolve().parent
MODEL_URL = (
    "https://storage.googleapis.com/mediapipe-models/pose_landmarker/"
    "pose_landmarker_heavy/float16/1/pose_landmarker_heavy.task"
)


def create_pose_detector(model_path: Path):
    base_options = python.BaseOptions(model_asset_path=str(model_path))
    options = vision.PoseLandmarkerOptions(
        base_options=base_options,
        running_mode=vision.RunningMode.IMAGE,
        min_pose_detection_confidence=0.6,
        min_pose_presence_confidence=0.6,
        min_tracking_confidence=0.6,
    )
    return vision.PoseLandmarker.create_from_options(options)


def write_video_to_bundle(bundle: zipfile.ZipFile, source_video: Path, fps: float):
    if source_video.suffix.lower() == ".mp4":
        bundle.write(source_video, arcname="video.mp4")
        return None

    handle = tempfile.NamedTemporaryFile(prefix="template_video_", suffix=".mp4", delete=False)
    temp_path = Path(handle.name)
    handle.close()

    cap = cv2.VideoCapture(str(source_video))
    width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)) or 1280
    height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT)) or 720
    writer = cv2.VideoWriter(
        str(temp_path),
        cv2.VideoWriter_fourcc(*"mp4v"),
        fps if fps > 0 else 30.0,
        (width, height),
    )
    try:
        while True:
            ok, frame = cap.read()
            if not ok:
                break
            writer.write(frame)
    finally:
        cap.release()
        writer.release()

    bundle.write(temp_path, arcname="video.mp4")
    return temp_path


class ExportWorker(QObject):
    progress = Signal(int, int, str)
    finished = Signal(object, object, object, object)
    failed = Signal(str)

    def __init__(self, model_path: Path, source_video: Path, save_path: Path, metadata: dict, kb_content: str):
        super().__init__()
        self.model_path = model_path
        self.source_video = source_video
        self.save_path = save_path
        self.metadata = metadata
        self.kb_content = kb_content

    def run(self):
        detector = None
        cap = None
        temp_video_path = None
        try:
            detector = create_pose_detector(self.model_path)
            cap = cv2.VideoCapture(str(self.source_video))
            if not cap.isOpened():
                raise RuntimeError("无法读取视频文件。")

            fps = cap.get(cv2.CAP_PROP_FPS)
            fps = fps if fps and fps > 0 else float(self.metadata.get("fps", 30.0) or 30.0)
            total_frames = max(int(cap.get(cv2.CAP_PROP_FRAME_COUNT)), 1)

            sequence = []
            frame_idx = 0
            while True:
                ok, frame = cap.read()
                if not ok:
                    break

                image_rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
                mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=image_rgb)
                results = detector.detect(mp_image)

                if results.pose_landmarks:
                    frame_data = {
                        "timestamp_ms": int((frame_idx / max(fps, 1.0)) * 1000),
                        "keypoints": [
                            {
                                "x": landmark.x,
                                "y": landmark.y,
                                "z": landmark.z,
                                "visibility": landmark.visibility,
                            }
                            for landmark in results.pose_landmarks[0]
                        ],
                    }
                    if results.pose_world_landmarks:
                        frame_data["world_keypoints"] = [
                            {
                                "x": landmark.x,
                                "y": landmark.y,
                                "z": landmark.z,
                                "visibility": landmark.visibility,
                            }
                            for landmark in results.pose_world_landmarks[0]
                        ]
                    sequence.append(frame_data)

                frame_idx += 1
                if frame_idx % 6 == 0 or frame_idx == total_frames:
                    self.progress.emit(frame_idx, total_frames, "正在提取动作序列...")

            metadata = dict(self.metadata)
            metadata["fps"] = round(fps, 2)
            metadata["total_frames"] = total_frames
            metadata["valid_frames"] = len(sequence)
            metadata["keypoint_count"] = 33
            metadata["generator"] = "动作模板生成器 - Qt Studio"
            metadata["version"] = "0.3"

            payload = {
                "metadata": metadata,
                "sequence": sequence,
            }

            with zipfile.ZipFile(self.save_path, "w", compression=zipfile.ZIP_DEFLATED) as bundle:
                bundle.writestr("sequence.json", json.dumps(payload, ensure_ascii=False, indent=2))
                bundle.writestr("KB.md", self.kb_content)
                bundle.writestr("metadata.json", json.dumps(metadata, ensure_ascii=False, indent=2))
                temp_video_path = write_video_to_bundle(bundle, self.source_video, fps)

            self.finished.emit(metadata, sequence, self.kb_content, self.save_path)
        except Exception as exc:
            self.failed.emit(str(exc))
        finally:
            if cap:
                cap.release()
            if detector:
                detector.close()
            if temp_video_path and temp_video_path.exists():
                temp_video_path.unlink(missing_ok=True)


class PoseTemplateStudio(QMainWindow):
    POSE_CONNECTIONS = [
        (0, 1), (1, 2), (2, 3), (3, 7), (0, 4), (4, 5), (5, 6), (6, 8),
        (9, 10), (11, 12), (11, 13), (13, 15), (15, 17), (15, 19), (15, 21),
        (17, 19), (12, 14), (14, 16), (16, 18), (16, 20), (16, 22), (18, 20),
        (11, 23), (12, 24), (23, 24), (23, 25), (24, 26), (25, 27), (26, 28),
        (27, 29), (28, 30), (29, 31), (30, 32), (27, 31), (28, 32),
    ]

    def __init__(self):
        super().__init__()
        self.model_path = SCRIPT_DIR / "pose_landmarker_heavy.task"
        self.temp_dirs = []

        self.video_path = None
        self.cap = None
        self.fps = 30.0
        self.total_frames = 0
        self.current_frame_idx = 0
        self.is_exporting = False
        self.is_scrubbing = False
        self.is_playing = False

        self.current_results = None
        self.last_frame_landmarks = None
        self.last_world_landmarks = None

        self.template_sequence = []
        self.template_metadata = {}
        self.template_kb = ""

        self.view_elev = 18
        self.view_azim = -64

        self.preview_detector = None
        self.export_thread = None
        self.export_worker = None

        self.playback_timer = QTimer(self)
        self.playback_timer.timeout.connect(self._advance_playback)
        self.scrub_timer = QTimer(self)
        self.scrub_timer.setSingleShot(True)
        self.scrub_timer.timeout.connect(self._show_current_frame)

        self.resize_timer = QTimer(self)
        self.resize_timer.setSingleShot(True)
        self.resize_timer.timeout.connect(self._refresh_preview_after_resize)

        self.setWindowTitle("动作模板生成器")
        self.resize(1620, 980)
        self.setMinimumSize(1380, 860)
        self._apply_styles()
        self._ensure_model_exists()
        self.preview_detector = create_pose_detector(self.model_path)
        self._build_ui()
        self._reset_template_state()
        self._show_empty_preview()
        self._render_3d_skeleton(None)
        self._set_status("准备就绪。请先打开一个标准动作视频，或导入现有 .mb 模板包。")

    def _apply_styles(self):
        self.setStyleSheet(
            """
            QMainWindow, QWidget {
                background: #10151C;
                color: #F4F7FA;
                font-family: "Segoe UI";
                font-size: 13px;
            }
            QFrame#Card {
                background: #171E27;
                border: 1px solid #273241;
                border-radius: 16px;
            }
            QFrame#Surface {
                background: #0A0F14;
                border: 1px solid #1B2531;
                border-radius: 14px;
            }
            QLabel#Title {
                font-size: 26px;
                font-weight: 700;
                color: #F4F7FA;
            }
            QLabel#Subtitle {
                font-size: 13px;
                color: #97A5B3;
            }
            QLabel#CardTitle {
                font-size: 15px;
                font-weight: 600;
                color: #F4F7FA;
            }
            QLabel#Muted {
                color: #97A5B3;
            }
            QPushButton {
                background: #202A36;
                border: 1px solid #2F3A49;
                border-radius: 10px;
                padding: 9px 14px;
                color: #F4F7FA;
                font-weight: 500;
            }
            QPushButton:hover {
                background: #263140;
            }
            QPushButton:disabled {
                color: #74808D;
                background: #171E27;
                border-color: #222D3A;
            }
            QPushButton#accent {
                background: #28B6A3;
                border: 1px solid #28B6A3;
                color: white;
                font-weight: 700;
            }
            QPushButton#accent:hover {
                background: #229C8C;
            }
            QSlider::groove:horizontal {
                border: 0px;
                height: 8px;
                background: #25303D;
                border-radius: 4px;
            }
            QSlider::handle:horizontal {
                background: #28B6A3;
                border: 0px;
                width: 18px;
                margin: -6px 0;
                border-radius: 9px;
            }
            QTabWidget::pane {
                border: 1px solid #273241;
                top: -1px;
                background: #171E27;
                border-radius: 0 0 16px 16px;
            }
            QTabBar::tab {
                background: #1D2631;
                color: #97A5B3;
                border: 1px solid #273241;
                border-bottom: 0px;
                border-top-left-radius: 10px;
                border-top-right-radius: 10px;
                padding: 10px 16px;
                margin-right: 4px;
            }
            QTabBar::tab:selected {
                background: #171E27;
                color: #F4F7FA;
            }
            QTextEdit, QPlainTextEdit, QLineEdit {
                background: #1D2631;
                border: 1px solid #2A3441;
                border-radius: 12px;
                color: #F4F7FA;
                selection-background-color: #28B6A3;
                selection-color: white;
                padding: 8px;
                font-family: "Consolas";
                font-size: 13px;
            }
            QStatusBar {
                background: #0D1218;
                color: #97A5B3;
                border-top: 1px solid #1A2430;
            }
            QProgressBar {
                background: #1D2631;
                border: 1px solid #2A3441;
                border-radius: 8px;
                text-align: center;
                color: #F4F7FA;
            }
            QProgressBar::chunk {
                background: #28B6A3;
                border-radius: 8px;
            }
            """
        )

    def _build_ui(self):
        central = QWidget()
        self.setCentralWidget(central)
        root = QVBoxLayout(central)
        root.setContentsMargins(16, 16, 16, 16)
        root.setSpacing(12)

        root.addWidget(self._build_header_card())

        workspace = QSplitter(Qt.Horizontal)
        workspace.setChildrenCollapsible(False)
        workspace.addWidget(self._build_left_workspace())
        workspace.addWidget(self._build_right_workspace())
        workspace.setStretchFactor(0, 11)
        workspace.setStretchFactor(1, 10)
        root.addWidget(workspace, 1)

        status = QStatusBar()
        self.setStatusBar(status)
        self.progress_bar = QProgressBar()
        self.progress_bar.setFixedWidth(220)
        self.progress_bar.setValue(0)
        self.progress_bar.setTextVisible(True)
        status.addPermanentWidget(self.progress_bar)

    def _build_header_card(self):
        card = self._make_card()
        layout = QHBoxLayout(card)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.setSpacing(16)

        text_col = QVBoxLayout()
        title = QLabel("动作模板生成器")
        title.setObjectName("Title")
        subtitle = QLabel(
            "把标准体操动作视频提取为 .mb 模板包，并在同一工作台里维护知识库、动作序列和元数据。"
        )
        subtitle.setObjectName("Subtitle")
        subtitle.setWordWrap(True)
        text_col.addWidget(title)
        text_col.addWidget(subtitle)
        layout.addLayout(text_col, 1)

        button_row = QHBoxLayout()
        button_row.setSpacing(8)

        self.open_video_btn = QPushButton("打开视频")
        self.open_video_btn.clicked.connect(self._choose_video)
        button_row.addWidget(self.open_video_btn)

        self.import_bundle_btn = QPushButton("导入 .mb")
        self.import_bundle_btn.clicked.connect(self.import_template_mb)
        button_row.addWidget(self.import_bundle_btn)

        self.generate_btn = QPushButton("从视频生成模板")
        self.generate_btn.setObjectName("accent")
        self.generate_btn.clicked.connect(self.fast_export_template)
        self.generate_btn.setEnabled(False)
        button_row.addWidget(self.generate_btn)

        self.export_current_btn = QPushButton("导出当前模板")
        self.export_current_btn.clicked.connect(self.export_current_template)
        self.export_current_btn.setEnabled(False)
        button_row.addWidget(self.export_current_btn)

        layout.addLayout(button_row)
        return card

    def _build_left_workspace(self):
        container = QWidget()
        layout = QVBoxLayout(container)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(12)

        layout.addWidget(self._build_video_card(), 1)
        layout.addWidget(self._build_transport_card())
        layout.addWidget(self._build_template_state_card())
        return container

    def _build_right_workspace(self):
        tabs = QTabWidget()
        tabs.addTab(self._build_3d_card(), "3D 预览")
        tabs.addTab(self._build_editor_card(), "模板编辑")
        self.right_workspace_tabs = tabs
        return tabs

    def _build_video_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        header = QHBoxLayout()
        title_col = QVBoxLayout()
        label = QLabel("视频预览")
        label.setObjectName("CardTitle")
        self.video_info_label = QLabel("未加载视频")
        self.video_info_label.setObjectName("Muted")
        title_col.addWidget(label)
        title_col.addWidget(self.video_info_label)
        header.addLayout(title_col, 1)

        detect_col = QVBoxLayout()
        self.detect_info_label = QLabel("关键点 0 | 未检测")
        detect_font = QFont("Segoe UI", 10)
        detect_font.setBold(True)
        self.detect_info_label.setFont(detect_font)
        self.frame_info_label = QLabel("帧 0 / 0")
        self.frame_info_label.setObjectName("Muted")
        detect_col.addWidget(self.detect_info_label, 0, Qt.AlignRight)
        detect_col.addWidget(self.frame_info_label, 0, Qt.AlignRight)
        header.addLayout(detect_col)
        layout.addLayout(header)

        surface = self._make_surface()
        surface_layout = QVBoxLayout(surface)
        surface_layout.setContentsMargins(12, 12, 12, 12)
        self.video_preview = QLabel()
        self.video_preview.setAlignment(Qt.AlignCenter)
        self.video_preview.setMinimumSize(720, 460)
        self.video_preview.setWordWrap(True)
        self.video_preview.setSizePolicy(QSizePolicy.Expanding, QSizePolicy.Expanding)
        surface_layout.addWidget(self.video_preview)
        layout.addWidget(surface, 1)
        return card

    def _build_transport_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        top = QHBoxLayout()
        self.back_second_btn = QPushButton("-1 秒")
        self.back_second_btn.clicked.connect(lambda: self._seek_seconds(-1))
        self.back_second_btn.setEnabled(False)
        top.addWidget(self.back_second_btn)

        self.prev_frame_btn = QPushButton("上一帧")
        self.prev_frame_btn.clicked.connect(lambda: self._step_frame(-1))
        self.prev_frame_btn.setEnabled(False)
        top.addWidget(self.prev_frame_btn)

        self.play_btn = QPushButton("播放")
        self.play_btn.setObjectName("accent")
        self.play_btn.clicked.connect(self._toggle_playback)
        self.play_btn.setEnabled(False)
        top.addWidget(self.play_btn)

        self.next_frame_btn = QPushButton("下一帧")
        self.next_frame_btn.clicked.connect(lambda: self._step_frame(1))
        self.next_frame_btn.setEnabled(False)
        top.addWidget(self.next_frame_btn)

        self.forward_second_btn = QPushButton("+1 秒")
        self.forward_second_btn.clicked.connect(lambda: self._seek_seconds(1))
        self.forward_second_btn.setEnabled(False)
        top.addWidget(self.forward_second_btn)
        top.addStretch(1)

        self.time_info_label = QLabel("00:00.00 / 00:00.00")
        self.time_info_label.setObjectName("Muted")
        top.addWidget(self.time_info_label)
        layout.addLayout(top)

        self.frame_slider = QSlider(Qt.Horizontal)
        self.frame_slider.setRange(0, 0)
        self.frame_slider.setEnabled(False)
        self.frame_slider.sliderPressed.connect(self._on_slider_pressed)
        self.frame_slider.sliderReleased.connect(self._on_slider_released)
        self.frame_slider.valueChanged.connect(self._on_slider_value_changed)
        layout.addWidget(self.frame_slider)
        return card

    def _build_template_state_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        label = QLabel("模板状态")
        label.setObjectName("CardTitle")
        layout.addWidget(label)

        self.template_state_label = QLabel()
        self.template_state_label.setObjectName("Muted")
        self.template_state_label.setWordWrap(True)
        layout.addWidget(self.template_state_label)
        return card

    def _build_3d_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        top = QHBoxLayout()
        title_col = QVBoxLayout()
        label = QLabel("3D 骨架预览")
        label.setObjectName("CardTitle")
        desc = QLabel("拖动右侧画布可自由旋转视角，播放与拖帧时会保持当前观察角度。")
        desc.setObjectName("Muted")
        desc.setWordWrap(True)
        title_col.addWidget(label)
        title_col.addWidget(desc)
        top.addLayout(title_col, 1)

        for text, elev, azim in (
            ("正视", 12, -90),
            ("侧视", 12, 0),
            ("俯视", 88, -90),
            ("等轴测", 18, -64),
        ):
            btn = QPushButton(text)
            btn.clicked.connect(lambda _checked=False, e=elev, a=azim: self._set_3d_view(e, a))
            top.addWidget(btn)
        layout.addLayout(top)

        surface = self._make_surface()
        surface_layout = QVBoxLayout(surface)
        surface_layout.setContentsMargins(10, 10, 10, 10)
        surface_layout.setSpacing(0)

        self.figure = Figure(figsize=(6.8, 6.2), dpi=100, facecolor="#0A0F14")
        self.ax = self.figure.add_subplot(111, projection="3d")
        self.canvas_3d = FigureCanvasQTAgg(self.figure)
        self.canvas_3d.setMinimumHeight(520)
        self.canvas_3d.mpl_connect("button_release_event", self._remember_current_view)
        self.canvas_3d.mpl_connect("motion_notify_event", self._track_3d_motion)
        surface_layout.addWidget(self.canvas_3d)
        layout.addWidget(surface, 1)
        return card

    def _build_editor_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        title = QLabel("模板编辑工作台")
        title.setObjectName("CardTitle")
        desc = QLabel("知识库、动作序列和元数据都在这里完成维护，不再依赖弹窗编辑。")
        desc.setObjectName("Muted")
        desc.setWordWrap(True)
        layout.addWidget(title)
        layout.addWidget(desc)

        tabs = QTabWidget()
        tabs.addTab(self._build_kb_tab(), "知识库 KB")
        tabs.addTab(self._build_sequence_tab(), "动作序列 JSON")
        tabs.addTab(self._build_metadata_tab(), "元数据")
        self.editor_tabs = tabs
        layout.addWidget(tabs, 1)
        return card

    def _build_kb_tab(self):
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(10, 10, 10, 10)
        layout.setSpacing(10)

        top = QHBoxLayout()
        info = QLabel("这里写给 AI 的动作说明、关键技术要点、常见错误与纠正建议。")
        info.setObjectName("Muted")
        top.addWidget(info, 1)

        restore_btn = QPushButton("恢复默认 KB")
        restore_btn.clicked.connect(self._restore_default_kb)
        top.addWidget(restore_btn)

        save_btn = QPushButton("保存草稿")
        save_btn.clicked.connect(self._save_editor_draft)
        top.addWidget(save_btn)
        layout.addLayout(top)

        self.kb_editor = QTextEdit()
        layout.addWidget(self.kb_editor, 1)
        return page

    def _build_sequence_tab(self):
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(10, 10, 10, 10)
        layout.setSpacing(10)

        top = QHBoxLayout()
        info = QLabel("可以直接修正 sequence.json，也可以把当前预览帧插入序列。")
        info.setObjectName("Muted")
        top.addWidget(info, 1)

        insert_btn = QPushButton("插入当前帧")
        insert_btn.clicked.connect(self._insert_current_frame_into_sequence)
        top.addWidget(insert_btn)

        format_btn = QPushButton("格式化 JSON")
        format_btn.clicked.connect(self._format_sequence_json)
        top.addWidget(format_btn)

        validate_btn = QPushButton("校验 JSON")
        validate_btn.clicked.connect(self._validate_sequence_json)
        top.addWidget(validate_btn)
        layout.addLayout(top)

        self.sequence_editor = QPlainTextEdit()
        layout.addWidget(self.sequence_editor, 1)
        return page

    def _build_metadata_tab(self):
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(10, 10, 10, 10)
        layout.setSpacing(10)

        form_box = QGroupBox("模板信息")
        form_box.setStyleSheet("QGroupBox { border: 1px solid #273241; border-radius: 14px; margin-top: 8px; padding-top: 14px; }")
        form_layout = QFormLayout(form_box)
        form_layout.setContentsMargins(14, 18, 14, 14)
        form_layout.setSpacing(12)

        self.title_input = QLineEdit()
        form_layout.addRow("模板标题", self.title_input)

        self.author_input = QLineEdit()
        form_layout.addRow("作者", self.author_input)

        self.description_editor = QTextEdit()
        self.description_editor.setMinimumHeight(140)
        form_layout.addRow("描述", self.description_editor)

        layout.addWidget(form_box)

        note = QLabel("fps、总帧数、有效帧数、关键点数量、生成器版本会在导出时自动刷新。")
        note.setObjectName("Muted")
        note.setWordWrap(True)
        layout.addWidget(note)

        bottom = QHBoxLayout()
        bottom.addStretch(1)
        save_btn = QPushButton("保存草稿")
        save_btn.clicked.connect(self._save_editor_draft)
        bottom.addWidget(save_btn)
        layout.addLayout(bottom)
        layout.addStretch(1)
        return page

    def _make_card(self):
        frame = QFrame()
        frame.setObjectName("Card")
        return frame

    def _make_surface(self):
        frame = QFrame()
        frame.setObjectName("Surface")
        return frame

    def _ensure_model_exists(self):
        if self.model_path.exists():
            return
        urllib.request.urlretrieve(MODEL_URL, self.model_path)

    def _set_status(self, text: str):
        self.statusBar().showMessage(text)

    def _choose_video(self):
        path, _ = QFileDialog.getOpenFileName(
            self,
            "选择标准动作视频",
            str(SCRIPT_DIR),
            "Video files (*.mp4 *.mov *.avi *.mkv);;All files (*.*)",
        )
        if path:
            self._load_video_from_path(Path(path), reset_template=True)

    def _load_video_from_path(self, path: Path, reset_template: bool):
        if self.cap:
            self.cap.release()
            self.cap = None
        self._stop_playback()

        self.video_path = path
        self.cap = cv2.VideoCapture(str(path))
        if not self.cap.isOpened():
            self.cap = None
            self.video_path = None
            QMessageBox.critical(self, "打开失败", f"无法读取视频文件：\n{path}")
            self._show_empty_preview("视频打开失败")
            return

        fps = self.cap.get(cv2.CAP_PROP_FPS)
        self.fps = fps if fps and fps > 0 else 30.0
        self.total_frames = max(int(self.cap.get(cv2.CAP_PROP_FRAME_COUNT)), 1)
        self.current_frame_idx = 0

        if reset_template:
            self._reset_template_state(title=path.stem)
        else:
            self._sync_state_to_editors()

        self.video_info_label.setText(f"{path.name} | {self.fps:.2f} FPS | {self.total_frames} 帧")
        self.frame_slider.blockSignals(True)
        self.frame_slider.setRange(0, max(self.total_frames - 1, 0))
        self.frame_slider.setValue(0)
        self.frame_slider.blockSignals(False)
        self.frame_slider.setEnabled(True)
        for button in (
            self.back_second_btn,
            self.prev_frame_btn,
            self.play_btn,
            self.next_frame_btn,
            self.forward_second_btn,
            self.generate_btn,
            self.export_current_btn,
        ):
            button.setEnabled(True)
        self.play_btn.setText("播放")

        self._show_current_frame()
        self._refresh_template_stats()
        self._set_status(f"已加载视频：{path.name}")

    def _clear_video_state(self, reset_timing: bool):
        self._stop_playback()
        if self.cap:
            self.cap.release()
            self.cap = None
        self.video_path = None
        self.current_frame_idx = 0
        if reset_timing:
            self.fps = 30.0
            self.total_frames = 0
        self.video_info_label.setText("未加载视频")
        self.frame_slider.blockSignals(True)
        self.frame_slider.setRange(0, 0)
        self.frame_slider.setValue(0)
        self.frame_slider.blockSignals(False)
        self.frame_slider.setEnabled(False)
        for button in (
            self.back_second_btn,
            self.prev_frame_btn,
            self.play_btn,
            self.next_frame_btn,
            self.forward_second_btn,
            self.generate_btn,
        ):
            button.setEnabled(False)
        self.play_btn.setText("播放")
        self._show_empty_preview("模板包中未包含视频")
        self._refresh_template_stats()

    def _reset_template_state(self, title: str | None = None):
        resolved_title = title or (self.video_path.stem if self.video_path else "未命名动作")
        self.template_sequence = []
        self.template_metadata = self._default_metadata(resolved_title)
        self.template_kb = self._default_kb_content(resolved_title)
        self._sync_state_to_editors()
        self._refresh_template_stats()
        self.export_current_btn.setEnabled(self.video_path is not None)

    def _default_metadata(self, title: str):
        return {
            "title": title,
            "fps": round(self.fps, 2),
            "total_frames": self.total_frames,
            "valid_frames": len(self.template_sequence),
            "keypoint_count": 33,
            "generator": "动作模板生成器 - Qt Studio",
            "version": "0.3",
            "author": "",
            "description": "",
        }

    def _default_kb_content(self, title: str):
        return (
            f"# {title} 动作建议库\n\n"
            "## 动作概述\n"
            "- 适用项目：\n"
            "- 训练目标：\n"
            "- 难度等级：\n\n"
            "## 关键技术要点\n"
            "- 起始姿态：\n"
            "- 发力顺序：\n"
            "- 落地或收势要求：\n\n"
            "## 常见错误与纠正\n"
            "### 错误 1\n"
            "- 表现：\n"
            "- 原因：\n"
            "- 纠正建议：\n\n"
            "## AI 反馈提示词\n"
            "- 请结合模板动作序列与学生动作序列，从时序、幅度、节奏、稳定性四个角度给出优化建议。\n"
        )

    def _sync_state_to_editors(self):
        metadata = dict(self.template_metadata)
        metadata["fps"] = round(self.fps, 2)
        metadata["total_frames"] = self.total_frames
        metadata["valid_frames"] = len(self.template_sequence)
        metadata["keypoint_count"] = 33
        self.template_metadata = metadata

        self.kb_editor.setPlainText(self.template_kb)
        payload = {
            "metadata": self.template_metadata,
            "sequence": self.template_sequence,
        }
        self.sequence_editor.setPlainText(json.dumps(payload, ensure_ascii=False, indent=2))
        self.title_input.setText(self.template_metadata.get("title", ""))
        self.author_input.setText(self.template_metadata.get("author", ""))
        self.description_editor.setPlainText(self.template_metadata.get("description", ""))

    def _refresh_template_stats(self):
        title = self.title_input.text().strip() or self.template_metadata.get("title", "未命名动作")
        total_frames = self.template_metadata.get("total_frames", self.total_frames)
        fps = self.template_metadata.get("fps", self.fps)
        lines = [
            f"标题：{title}",
            f"视频：{self.video_path.name if self.video_path else '未绑定'}",
            f"FPS：{fps}",
            f"总帧数：{total_frames}",
            f"有效关键点帧：{len(self.template_sequence)}",
            "导出内容：video.mp4 + sequence.json + KB.md + metadata.json",
        ]
        self.template_state_label.setText("\n".join(lines))

    def _show_empty_preview(self, message: str = "未加载视频"):
        self.current_results = None
        self.last_frame_landmarks = None
        self.last_world_landmarks = None
        self.video_preview.setPixmap(QPixmap())
        self.video_preview.setText(
            f"{message}\n\n左侧用于逐帧检查视频和骨架叠加。\n右侧工作台负责 3D 观察、知识库编辑和模板维护。"
        )
        self.detect_info_label.setText("关键点 0 | 未检测")
        self.frame_info_label.setText("帧 0 / 0")
        self.time_info_label.setText("00:00.00 / 00:00.00")

    def _format_seconds(self, frame_idx: int):
        seconds_total = frame_idx / self.fps if self.fps else 0
        minutes = int(seconds_total // 60)
        seconds = seconds_total % 60
        return f"{minutes:02d}:{seconds:05.2f}"

    def _refresh_preview_after_resize(self):
        if self.cap and not self.is_exporting:
            self._show_current_frame()
        else:
            self._render_3d_skeleton(None if not self.current_results else self.current_results)

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self.resize_timer.start(120)

    def _read_frame(self, frame_idx: int):
        if not self.cap:
            return None
        safe_idx = max(0, min(frame_idx, self.total_frames - 1))
        self.cap.set(cv2.CAP_PROP_POS_FRAMES, safe_idx)
        ok, frame = self.cap.read()
        if not ok:
            return None
        return frame

    def _detect_pose(self, frame):
        image_rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
        mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=image_rgb)
        return self.preview_detector.detect(mp_image)

    def _show_current_frame(self):
        self.scrub_timer.stop()
        if not self.cap:
            self._show_empty_preview()
            self._render_3d_skeleton(None)
            return

        frame = self._read_frame(self.current_frame_idx)
        if frame is None:
            return

        self.current_results = self._detect_pose(frame)
        self.last_frame_landmarks = None
        self.last_world_landmarks = None

        if self.current_results and self.current_results.pose_landmarks:
            self.last_frame_landmarks = [
                {
                    "x": landmark.x,
                    "y": landmark.y,
                    "z": landmark.z,
                    "visibility": landmark.visibility,
                }
                for landmark in self.current_results.pose_landmarks[0]
            ]
        if self.current_results and self.current_results.pose_world_landmarks:
            self.last_world_landmarks = [
                {
                    "x": landmark.x,
                    "y": landmark.y,
                    "z": landmark.z,
                    "visibility": landmark.visibility,
                }
                for landmark in self.current_results.pose_world_landmarks[0]
            ]

        self._render_2d_video(frame, self.current_results)
        self._render_3d_skeleton(self.current_results)

        keypoint_count = len(self.last_frame_landmarks or [])
        self.detect_info_label.setText(f"关键点 {keypoint_count} | {'检测成功' if keypoint_count else '未检测'}")
        self.frame_info_label.setText(f"帧 {self.current_frame_idx + 1} / {self.total_frames}")
        self.time_info_label.setText(
            f"{self._format_seconds(self.current_frame_idx)} / "
            f"{self._format_seconds(max(self.total_frames - 1, 0))}"
        )

        if not self.is_scrubbing:
            self.frame_slider.blockSignals(True)
            self.frame_slider.setValue(self.current_frame_idx)
            self.frame_slider.blockSignals(False)

    def _render_2d_video(self, frame, results):
        canvas = frame.copy()
        if results and results.pose_landmarks:
            landmarks = results.pose_landmarks[0]
            height, width = canvas.shape[:2]
            for start_idx, end_idx in self.POSE_CONNECTIONS:
                start = landmarks[start_idx]
                end = landmarks[end_idx]
                p1 = (int(start.x * width), int(start.y * height))
                p2 = (int(end.x * width), int(end.y * height))
                cv2.line(canvas, p1, p2, (40, 182, 163), 2, cv2.LINE_AA)
            for landmark in landmarks:
                center = (int(landmark.x * width), int(landmark.y * height))
                color = (243, 181, 98) if landmark.visibility < 0.5 else (255, 255, 255)
                cv2.circle(canvas, center, 4, color, -1, cv2.LINE_AA)
                cv2.circle(canvas, center, 7, (40, 182, 163), 1, cv2.LINE_AA)

        target_width = max(self.video_preview.width() - 20, 320)
        target_height = max(self.video_preview.height() - 20, 240)
        scale = min(target_width / canvas.shape[1], target_height / canvas.shape[0])
        scale = max(scale, 0.1)
        resized = cv2.resize(
            canvas,
            (max(int(canvas.shape[1] * scale), 1), max(int(canvas.shape[0] * scale), 1)),
            interpolation=cv2.INTER_AREA,
        )
        rgb = cv2.cvtColor(resized, cv2.COLOR_BGR2RGB)
        height, width, channels = rgb.shape
        image = QImage(rgb.data, width, height, channels * width, QImage.Format_RGB888).copy()
        pixmap = QPixmap.fromImage(image)
        self.video_preview.setText("")
        self.video_preview.setPixmap(pixmap)

    def _render_3d_skeleton(self, results):
        self._remember_current_view()
        self.ax.clear()
        self.ax.set_facecolor("#0A0F14")
        self.ax.xaxis.set_pane_color((0.0, 0.0, 0.0, 0.0))
        self.ax.yaxis.set_pane_color((0.0, 0.0, 0.0, 0.0))
        self.ax.zaxis.set_pane_color((0.0, 0.0, 0.0, 0.0))
        self.ax.grid(False)
        self.ax.set_axis_off()

        if results and results.pose_world_landmarks:
            world_landmarks = results.pose_world_landmarks[0]
            xs = [landmark.x for landmark in world_landmarks]
            depths = [-landmark.z for landmark in world_landmarks]
            heights = [-landmark.y for landmark in world_landmarks]

            for start_idx, end_idx in self.POSE_CONNECTIONS:
                self.ax.plot(
                    [xs[start_idx], xs[end_idx]],
                    [depths[start_idx], depths[end_idx]],
                    [heights[start_idx], heights[end_idx]],
                    color="#28B6A3",
                    linewidth=2.1,
                )
            self.ax.scatter(xs, depths, heights, color="#F3B562", s=28, depthshade=False)

            min_x, max_x = min(xs), max(xs)
            min_y, max_y = min(depths), max(depths)
            min_z, max_z = min(heights), max(heights)
            span = max(max_x - min_x, max_y - min_y, max_z - min_z, 0.6) / 2 + 0.12
            center_x = (max_x + min_x) / 2
            center_y = (max_y + min_y) / 2
            center_z = (max_z + min_z) / 2
            self.ax.set_xlim(center_x - span, center_x + span)
            self.ax.set_ylim(center_y - span, center_y + span)
            self.ax.set_zlim(center_z - span, center_z + span)
            self.ax.set_box_aspect((1, 1, 1.45))
        else:
            self.ax.set_xlim(-0.8, 0.8)
            self.ax.set_ylim(-0.8, 0.8)
            self.ax.set_zlim(-0.8, 0.8)
            self.ax.set_box_aspect((1, 1, 1.3))
            self.ax.text2D(
                0.18,
                0.48,
                "未检测到 3D 世界坐标",
                transform=self.ax.transAxes,
                color="#97A5B3",
                fontsize=11,
            )

        self.ax.view_init(elev=self.view_elev, azim=self.view_azim)
        self.canvas_3d.draw_idle()

    def _remember_current_view(self, _event=None):
        self.view_elev = getattr(self.ax, "elev", self.view_elev)
        self.view_azim = getattr(self.ax, "azim", self.view_azim)

    def _track_3d_motion(self, event):
        if getattr(event, "button", None) is not None:
            self._remember_current_view()

    def _set_3d_view(self, elev: int, azim: int):
        self.view_elev = elev
        self.view_azim = azim
        self.ax.view_init(elev=elev, azim=azim)
        self.canvas_3d.draw_idle()

    def _on_slider_pressed(self):
        self.is_scrubbing = True
        self._stop_playback()

    def _on_slider_released(self):
        self.is_scrubbing = False
        self.scrub_timer.stop()
        self._show_current_frame()

    def _on_slider_value_changed(self, value: int):
        if self.is_exporting or not self.cap:
            return
        self.current_frame_idx = max(0, min(value, self.total_frames - 1))
        self.frame_info_label.setText(f"帧 {self.current_frame_idx + 1} / {self.total_frames}")
        self.time_info_label.setText(
            f"{self._format_seconds(self.current_frame_idx)} / "
            f"{self._format_seconds(max(self.total_frames - 1, 0))}"
        )
        self.scrub_timer.start(90)

    def _step_frame(self, delta: int):
        if not self.cap or self.is_exporting:
            return
        self._stop_playback()
        self.current_frame_idx = max(0, min(self.current_frame_idx + delta, self.total_frames - 1))
        self._show_current_frame()

    def _seek_seconds(self, delta_seconds: int):
        if not self.cap or self.is_exporting:
            return
        self._step_frame(int(delta_seconds * self.fps))

    def _toggle_playback(self):
        if not self.cap or self.is_exporting:
            return
        self._remember_current_view()
        self.is_playing = not self.is_playing
        self.play_btn.setText("暂停" if self.is_playing else "播放")
        if self.is_playing:
            self.playback_timer.start(max(int(1000 / max(self.fps, 1.0)), 1))
        else:
            self.playback_timer.stop()

    def _advance_playback(self):
        if not self.cap or self.is_exporting or not self.is_playing:
            self._stop_playback()
            return
        if self.current_frame_idx >= self.total_frames - 1:
            self._stop_playback()
            return
        self.current_frame_idx += 1
        self._show_current_frame()

    def _stop_playback(self):
        self.is_playing = False
        self.playback_timer.stop()
        self.play_btn.setText("播放")

    def _restore_default_kb(self):
        title = self.title_input.text().strip() or (self.video_path.stem if self.video_path else "未命名动作")
        self.kb_editor.setPlainText(self._default_kb_content(title))
        self._set_status("已恢复默认知识库模板。")

    def _build_metadata_from_editors(self):
        metadata = dict(self.template_metadata)
        metadata["title"] = self.title_input.text().strip() or metadata.get("title") or "未命名动作"
        metadata["author"] = self.author_input.text().strip()
        metadata["description"] = self.description_editor.toPlainText().strip()
        metadata["fps"] = round(self.fps, 2)
        metadata["total_frames"] = self.total_frames
        metadata["valid_frames"] = len(self.template_sequence)
        metadata["keypoint_count"] = 33
        metadata["generator"] = "动作模板生成器 - Qt Studio"
        metadata["version"] = "0.3"
        return metadata

    def _parse_sequence_editor(self):
        raw = self.sequence_editor.toPlainText().strip()
        if not raw:
            return {"metadata": self._build_metadata_from_editors(), "sequence": []}
        data = json.loads(raw)
        if not isinstance(data, dict):
            raise ValueError("sequence.json 顶层必须是对象。")
        if "sequence" not in data or not isinstance(data["sequence"], list):
            raise ValueError("sequence.json 必须包含数组字段 sequence。")
        return data

    def _save_editor_draft(self):
        try:
            data = self._parse_sequence_editor()
        except Exception as exc:
            QMessageBox.critical(self, "保存失败", f"sequence.json 不合法：\n{exc}")
            return False

        metadata = self._build_metadata_from_editors()
        metadata["valid_frames"] = len(data.get("sequence", []))
        data["metadata"] = metadata

        self.template_sequence = data.get("sequence", [])
        self.template_metadata = metadata
        self.template_kb = self.kb_editor.toPlainText().rstrip()
        self.sequence_editor.setPlainText(json.dumps(data, ensure_ascii=False, indent=2))
        self._refresh_template_stats()
        self.export_current_btn.setEnabled(True)
        self._set_status("已保存当前编辑草稿。")
        return True

    def _format_sequence_json(self):
        try:
            data = self._parse_sequence_editor()
        except Exception as exc:
            QMessageBox.critical(self, "格式化失败", f"sequence.json 不合法：\n{exc}")
            return
        data["metadata"] = self._build_metadata_from_editors()
        self.sequence_editor.setPlainText(json.dumps(data, ensure_ascii=False, indent=2))
        self._set_status("sequence.json 已格式化。")

    def _validate_sequence_json(self):
        try:
            data = self._parse_sequence_editor()
        except Exception as exc:
            QMessageBox.critical(self, "校验失败", f"sequence.json 不合法：\n{exc}")
            return
        QMessageBox.information(self, "校验通过", f"sequence.json 有效。\n共 {len(data.get('sequence', []))} 个动作帧。")

    def _insert_current_frame_into_sequence(self):
        if not self.last_frame_landmarks:
            QMessageBox.warning(self, "无法插入", "当前帧没有检测到关键点，请换一帧后再试。")
            return
        try:
            data = self._parse_sequence_editor()
        except Exception as exc:
            QMessageBox.critical(self, "插入失败", f"sequence.json 不合法：\n{exc}")
            return

        frame_entry = {
            "timestamp_ms": int((self.current_frame_idx / max(self.fps, 1.0)) * 1000),
            "keypoints": self.last_frame_landmarks,
        }
        if self.last_world_landmarks:
            frame_entry["world_keypoints"] = self.last_world_landmarks
        data.setdefault("sequence", []).append(frame_entry)
        data["metadata"] = self._build_metadata_from_editors()
        self.sequence_editor.setPlainText(json.dumps(data, ensure_ascii=False, indent=2))
        self._set_status(f"已将第 {self.current_frame_idx + 1} 帧插入动作序列。")

    def import_template_mb(self):
        path_str, _ = QFileDialog.getOpenFileName(
            self,
            "选择模板包",
            str(SCRIPT_DIR),
            "Motion Bundle (*.mb *.zip);;All files (*.*)",
        )
        if not path_str:
            return

        path = Path(path_str)
        try:
            with zipfile.ZipFile(path, "r") as bundle:
                names = set(bundle.namelist())
                self.template_kb = bundle.read("KB.md").decode("utf-8") if "KB.md" in names else ""
                sequence_data = json.loads(bundle.read("sequence.json").decode("utf-8")) if "sequence.json" in names else {"sequence": []}
                metadata_data = json.loads(bundle.read("metadata.json").decode("utf-8")) if "metadata.json" in names else {}

                if not isinstance(sequence_data, dict):
                    raise ValueError("sequence.json 顶层必须是对象。")

                self.template_sequence = sequence_data.get("sequence", [])
                merged_metadata = metadata_data or sequence_data.get("metadata", {}) or {}
                merged_metadata.setdefault("title", path.stem)
                merged_metadata.setdefault("author", "")
                merged_metadata.setdefault("description", "")
                self.template_metadata = merged_metadata

                self.fps = float(self.template_metadata.get("fps", self.fps) or self.fps)
                self.total_frames = int(self.template_metadata.get("total_frames", self.total_frames) or self.total_frames)

                video_entry = self._find_video_entry(bundle)
                extracted_video = self._extract_video_entry(bundle, video_entry) if video_entry else None

            if extracted_video:
                self._load_video_from_path(extracted_video, reset_template=False)
                self._sync_state_to_editors()
                self._set_status(f"已导入模板包并载入视频：{path.name}")
            else:
                self._clear_video_state(reset_timing=False)
                self._render_3d_skeleton(None)
                self._sync_state_to_editors()
                self._set_status(f"已导入模板包：{path.name}（无内置视频）")

            self.export_current_btn.setEnabled(True)
            self._refresh_template_stats()
            self.editor_tabs.setCurrentIndex(0)
            QMessageBox.information(
                self,
                "导入成功",
                f"模板包已载入。\n有效关键点帧：{len(self.template_sequence)}\n视频：{'已找到' if extracted_video else '未找到'}",
            )
        except Exception as exc:
            QMessageBox.critical(self, "导入失败", f"无法读取模板包：\n{exc}")

    def _find_video_entry(self, bundle: zipfile.ZipFile):
        video_candidates = [
            name for name in bundle.namelist()
            if Path(name).suffix.lower() in {".mp4", ".mov", ".avi", ".mkv"}
        ]
        if "video.mp4" in video_candidates:
            return "video.mp4"
        return video_candidates[0] if video_candidates else None

    def _extract_video_entry(self, bundle: zipfile.ZipFile, entry_name: str):
        temp_dir = Path(tempfile.mkdtemp(prefix="mb_preview_"))
        self.temp_dirs.append(temp_dir)
        target = temp_dir / Path(entry_name).name
        with bundle.open(entry_name, "r") as source, target.open("wb") as dest:
            shutil.copyfileobj(source, dest)
        return target

    def fast_export_template(self):
        if not self.video_path:
            return
        if self.is_exporting:
            return
        if not self._save_editor_draft():
            return

        save_path_str, _ = QFileDialog.getSaveFileName(
            self,
            "保存模板包",
            str(SCRIPT_DIR / f"{self.title_input.text().strip() or self.video_path.stem}.mb"),
            "Motion Bundle (*.mb)",
        )
        if not save_path_str:
            return

        metadata = self._build_metadata_from_editors()
        kb_content = self.kb_editor.toPlainText().rstrip()
        save_path = Path(save_path_str)
        self._begin_export_ui("正在逐帧提取动作序列...")

        self.export_thread = QThread(self)
        self.export_worker = ExportWorker(self.model_path, self.video_path, save_path, metadata, kb_content)
        self.export_worker.moveToThread(self.export_thread)
        self.export_thread.started.connect(self.export_worker.run)
        self.export_worker.progress.connect(self._on_export_progress)
        self.export_worker.finished.connect(self._on_export_finished)
        self.export_worker.failed.connect(self._on_export_failed)
        self.export_worker.finished.connect(self.export_thread.quit)
        self.export_worker.failed.connect(self.export_thread.quit)
        self.export_thread.finished.connect(self._cleanup_export_thread)
        self.export_thread.start()

    def _begin_export_ui(self, status: str):
        self.is_exporting = True
        self._stop_playback()
        self.progress_bar.setValue(0)
        self._set_status(status)
        for button in (
            self.open_video_btn,
            self.import_bundle_btn,
            self.generate_btn,
            self.export_current_btn,
            self.back_second_btn,
            self.prev_frame_btn,
            self.play_btn,
            self.next_frame_btn,
            self.forward_second_btn,
        ):
            button.setEnabled(False)
        self.frame_slider.setEnabled(False)

    def _finish_export_ui(self):
        self.is_exporting = False
        self.open_video_btn.setEnabled(True)
        self.import_bundle_btn.setEnabled(True)
        self.export_current_btn.setEnabled(True)
        if self.video_path:
            for button in (
                self.generate_btn,
                self.back_second_btn,
                self.prev_frame_btn,
                self.play_btn,
                self.next_frame_btn,
                self.forward_second_btn,
            ):
                button.setEnabled(True)
            self.frame_slider.setEnabled(True)

    def _on_export_progress(self, current: int, total: int, message: str):
        progress = min(int((current / max(total, 1)) * 100), 100)
        self.progress_bar.setValue(progress)
        self._set_status(f"{message} {current}/{total}")

    def _on_export_finished(self, metadata, sequence, kb_content, save_path):
        self.template_metadata = metadata
        self.template_sequence = sequence
        self.template_kb = kb_content
        self._sync_state_to_editors()
        self._refresh_template_stats()
        self.progress_bar.setValue(100)
        self._finish_export_ui()
        self._set_status(f"模板包已生成：{Path(save_path).name}")
        QMessageBox.information(
            self,
            "生成成功",
            f"模板包已保存到：\n{save_path}\n\n有效关键点帧：{len(sequence)}",
        )

    def _on_export_failed(self, error_text: str):
        self.progress_bar.setValue(0)
        self._finish_export_ui()
        self._set_status("导出失败。请检查视频格式、模型文件和编辑内容。")
        QMessageBox.critical(self, "导出失败", f"生成模板包时出错：\n{error_text}")

    def _cleanup_export_thread(self):
        if self.export_worker:
            self.export_worker.deleteLater()
            self.export_worker = None
        if self.export_thread:
            self.export_thread.deleteLater()
            self.export_thread = None

    def export_current_template(self):
        if not self._save_editor_draft():
            return

        save_path_str, _ = QFileDialog.getSaveFileName(
            self,
            "导出当前模板",
            str(SCRIPT_DIR / f"{self.title_input.text().strip() or 'template'}.mb"),
            "Motion Bundle (*.mb)",
        )
        if not save_path_str:
            return
        self._export_bundle_from_state(Path(save_path_str))

    def _export_bundle_from_state(self, save_path: Path):
        metadata = self._build_metadata_from_editors()
        metadata["valid_frames"] = len(self.template_sequence)
        payload = {
            "metadata": metadata,
            "sequence": self.template_sequence,
        }

        temp_video_path = None
        try:
            with zipfile.ZipFile(save_path, "w", compression=zipfile.ZIP_DEFLATED) as bundle:
                bundle.writestr("sequence.json", json.dumps(payload, ensure_ascii=False, indent=2))
                bundle.writestr("KB.md", self.kb_editor.toPlainText().rstrip())
                bundle.writestr("metadata.json", json.dumps(metadata, ensure_ascii=False, indent=2))
                if self.video_path and self.video_path.exists():
                    temp_video_path = write_video_to_bundle(bundle, self.video_path, self.fps)
            self._set_status(f"已导出当前模板：{save_path.name}")
            QMessageBox.information(self, "导出成功", f"模板包已保存到：\n{save_path}")
        except Exception as exc:
            QMessageBox.critical(self, "导出失败", f"打包当前模板时出错：\n{exc}")
        finally:
            if temp_video_path and temp_video_path.exists():
                temp_video_path.unlink(missing_ok=True)

    def _cleanup_temp_dirs(self):
        for temp_dir in self.temp_dirs:
            shutil.rmtree(temp_dir, ignore_errors=True)
        self.temp_dirs.clear()

    def closeEvent(self, event: QCloseEvent):
        self._stop_playback()
        self.scrub_timer.stop()
        self.resize_timer.stop()
        if self.cap:
            self.cap.release()
            self.cap = None
        if self.preview_detector:
            self.preview_detector.close()
            self.preview_detector = None
        if self.export_thread and self.export_thread.isRunning():
            self.export_thread.quit()
            self.export_thread.wait(5000)
        self._cleanup_temp_dirs()
        super().closeEvent(event)


def main():
    app = QApplication(sys.argv)
    window = PoseTemplateStudio()
    window.show()
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
