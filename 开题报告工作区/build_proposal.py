from __future__ import annotations

import shutil
import sys
from pathlib import Path

from docx import Document
from docx.enum.table import WD_CELL_VERTICAL_ALIGNMENT, WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_BREAK
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Inches, Pt


BODY_FONT = "宋体"
LATIN_FONT = "Times New Roman"


def set_run_font(run, size=12, bold=False, font=BODY_FONT):
    run.font.name = LATIN_FONT
    run.font.size = Pt(size)
    run.font.bold = bold
    rpr = run._element.get_or_add_rPr()
    rfonts = rpr.rFonts
    if rfonts is None:
        rfonts = OxmlElement("w:rFonts")
        rpr.insert(0, rfonts)
    rfonts.set(qn("w:ascii"), LATIN_FONT)
    rfonts.set(qn("w:hAnsi"), LATIN_FONT)
    rfonts.set(qn("w:eastAsia"), font)


def set_paragraph_format(paragraph, *, kind="body"):
    pf = paragraph.paragraph_format
    pf.space_before = Pt(0)
    pf.space_after = Pt(0)
    pf.keep_together = False
    pf.keep_with_next = False
    if kind == "title":
        paragraph.alignment = WD_ALIGN_PARAGRAPH.LEFT
        pf.first_line_indent = None
        pf.line_spacing = 1.25
    elif kind == "h1":
        paragraph.alignment = WD_ALIGN_PARAGRAPH.LEFT
        pf.first_line_indent = None
        pf.space_before = Pt(6)
        pf.space_after = Pt(2)
        pf.line_spacing = 1.3
        pf.keep_with_next = True
    elif kind == "h2":
        paragraph.alignment = WD_ALIGN_PARAGRAPH.LEFT
        pf.first_line_indent = None
        pf.space_before = Pt(3)
        pf.space_after = Pt(1)
        pf.line_spacing = 1.3
        pf.keep_with_next = True
    elif kind == "list":
        paragraph.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        pf.left_indent = Cm(0.74)
        pf.first_line_indent = Cm(-0.74)
        pf.line_spacing = 1.5
    elif kind == "reference":
        paragraph.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        pf.left_indent = Cm(0.74)
        pf.first_line_indent = Cm(-0.74)
        pf.line_spacing = 1.15
    elif kind == "center":
        paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
        pf.first_line_indent = None
        pf.line_spacing = 1.25
    else:
        paragraph.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        pf.first_line_indent = Cm(0.74)
        pf.line_spacing = 1.5


def clear_cell(cell):
    tc = cell._tc
    for child in list(tc):
        if child.tag != qn("w:tcPr"):
            tc.remove(child)
    cell.add_paragraph()


def add_para(cell, text="", *, kind="body", size=None, bold=None):
    if len(cell.paragraphs) == 1 and not cell.paragraphs[0].text and len(cell._tc) == 2:
        paragraph = cell.paragraphs[0]
    else:
        paragraph = cell.add_paragraph()
    set_paragraph_format(paragraph, kind=kind)
    if text:
        run = paragraph.add_run(text)
        if size is None:
            size = 14 if kind in {"title", "h1"} else 12
            if kind == "reference":
                size = 10.5
        if bold is None:
            bold = kind in {"title", "h1", "h2"}
        set_run_font(run, size=size, bold=bold)
    return paragraph


def set_cell_margins(cell, top=100, start=140, bottom=100, end=140):
    tc = cell._tc
    tc_pr = tc.get_or_add_tcPr()
    tc_mar = tc_pr.first_child_found_in("w:tcMar")
    if tc_mar is None:
        tc_mar = OxmlElement("w:tcMar")
        tc_pr.append(tc_mar)
    for m, v in (("top", top), ("start", start), ("bottom", bottom), ("end", end)):
        node = tc_mar.find(qn(f"w:{m}"))
        if node is None:
            node = OxmlElement(f"w:{m}")
            tc_mar.append(node)
        node.set(qn("w:w"), str(v))
        node.set(qn("w:type"), "dxa")


def shade_cell(cell, fill):
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = tc_pr.find(qn("w:shd"))
    if shd is None:
        shd = OxmlElement("w:shd")
        tc_pr.append(shd)
    shd.set(qn("w:fill"), fill)


def set_table_borders(table, color="808080", size="4"):
    tbl_pr = table._tbl.tblPr
    borders = tbl_pr.find(qn("w:tblBorders"))
    if borders is None:
        borders = OxmlElement("w:tblBorders")
        tbl_pr.append(borders)
    for edge in ("top", "left", "bottom", "right", "insideH", "insideV"):
        tag = borders.find(qn(f"w:{edge}"))
        if tag is None:
            tag = OxmlElement(f"w:{edge}")
            borders.append(tag)
        tag.set(qn("w:val"), "single")
        tag.set(qn("w:sz"), size)
        tag.set(qn("w:space"), "0")
        tag.set(qn("w:color"), color)


def set_cell_text(cell, text, *, size=10.5, bold=False, align="left"):
    clear_cell(cell)
    p = cell.paragraphs[0]
    p.paragraph_format.space_before = Pt(0)
    p.paragraph_format.space_after = Pt(0)
    p.paragraph_format.line_spacing = 1.15
    p.alignment = {
        "left": WD_ALIGN_PARAGRAPH.LEFT,
        "center": WD_ALIGN_PARAGRAPH.CENTER,
        "justify": WD_ALIGN_PARAGRAPH.JUSTIFY,
    }[align]
    r = p.add_run(text)
    set_run_font(r, size=size, bold=bold)
    cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.CENTER
    set_cell_margins(cell)


def add_compact_table(cell, headers, rows, widths):
    table = cell.add_table(rows=1, cols=len(headers))
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    table.autofit = False
    set_table_borders(table)
    for i, (header, width) in enumerate(zip(headers, widths)):
        table.columns[i].width = width
        set_cell_text(table.cell(0, i), header, size=10.5, bold=True, align="center")
        shade_cell(table.cell(0, i), "E7E7E7")
    set_repeat_table_header(table.rows[0])
    for row in rows:
        cells = table.add_row().cells
        for i, (value, width) in enumerate(zip(row, widths)):
            cells[i].width = width
            align = "center" if i == 0 else "left"
            set_cell_text(cells[i], value, size=10, align=align)
    return table


PURPOSE_PARAGRAPHS = [
    ("课题的目的意义：", "title"),
    ("1 研究背景", "h1"),
    (
        "倒立前滚翻是体操支撑、倒立与滚翻技术衔接中的典型复合动作，也是体育教育专业体操普修课中培养学生身体控制、空间定向、上肢支撑和自我保护能力的重要教材。动作完成需要学生在短时间内依次实现蹬摆与重心前移、双手支撑、身体接近倒立、屈臂低头含胸、团身滚动和起立平衡。其技术环节连续、身体姿态变化大，且包含短暂倒置状态，初学者容易出现蹬摆不足、塌肩屈肘、倒立线偏离、低头或团身时机不当、滚动不圆滑及起立不稳等问题。传统教学主要依赖教师示范、保护帮助和口头纠错，具有专业性和安全优势，但在班级教学中仍可能受到观察角度、反馈时机和个体练习次数的限制。",
        "body",
    ),
    (
        "从运动生物力学看，倒立前滚翻并非若干静态姿势的简单拼接，而是人体重心相对支撑面的连续转移。蹬摆阶段需借助下肢蹬地和摆动腿产生向上、向前的动量；手撑阶段通过腕、肘、肩关节形成稳定支撑链，使身体重心越过手的支撑区域；由倒立向前滚翻转换时，需要主动屈臂、低头含胸并及时屈髋团身，以缩短转动半径、维持向前角运动并降低头颈直接受力风险；滚动与起立阶段则要求身体圆背、重心沿垫面平稳过渡，并通过下肢伸展恢复稳定站立。因而，手间距、肘关节角、髋膝关节角、躯干倾斜、左右对称性以及各阶段衔接时序，既是技术评价依据，也是教学纠错的重要切入点[2,5-6]。",
        "body",
    ),
    (
        "从教育心理学看，体操技能学习同时受到动作表象、自我效能、注意焦点和反馈方式的影响。观察示范有助于建立动作表象，及时而具体的动作过程反馈可帮助学生把“动作感觉”与外显姿态联系起来；但反馈信息过多、过密又可能增加认知负荷，使学生形成对外部提示的依赖[8-14]。因此，本研究不把移动端机器视觉作为教师的替代者，而是把它设计为教师主导下的辅助反馈工具：以标准动作模板和专家规则为依据，将一次倒立前滚翻分为若干关键阶段，向学生提供骨架叠加、阶段标签、关键角度或相对距离偏差，并且每次最多呈现三条可执行建议；随着学习进程逐步降低反馈频率，鼓励学生先进行自我判断，再与程序反馈和教师评价核对。",
        "body",
    ),
    (
        "本项目现有移动端程序可利用普通手机摄像头获取人体姿态关键点，计算肘、髋、膝关节角度、躯干前倾与侧倾、手脚间距、肩髋水平误差及上下肢左右对称性；通过标准动作模板、阶段标记和动态时间规整完成动作时序对齐，并记录分阶段提示与练习视频。模板生成器允许体操教师根据倒立前滚翻的教学要点，人工确认关键阶段、阈值和纠错语句。上述功能与本课题需要的“可视化观察—阶段诊断—针对性练习—再评价”教学闭环相匹配，但单目视觉只能提供受拍摄角度影响的相对运动学信息，不能直接测量地面反作用力、关节力矩或损伤风险，也不能替代教师的保护帮助和安全决策。",
        "body",
    ),
    ("1.1 研究目的", "h1"),
    ("1）构建以体操技术规范为核心的倒立前滚翻分阶段评价指标体系和移动端动作模板，明确可由单目机器视觉辅助观察的关键运动学指标及其适用边界。", "list"),
    ("2）检验移动端姿态关键点、关节角和阶段对齐结果在倒立前滚翻教学场景中的可重复性，并与人工二维视频分析及体操教师评分进行对照。", "list"),
    ("3）通过体育教学准实验，比较“常规教学+普通视频回放”与“常规教学+移动端机器视觉反馈”对学生倒立前滚翻技术质量、保持效果和关键运动学偏差的影响。", "list"),
    ("4）考察分阶段、限量和渐隐式反馈对学生动作学习自我效能、错误识别能力、认知负荷和学习体验的影响，总结适合体操课堂的使用方式。", "list"),
    ("5）形成教师主导、技术辅助、安全优先的倒立前滚翻教学流程，为学校体操类运动技能的数字化评价提供可复制的实践方案。", "list"),
    ("1.2 研究意义", "h1"),
    ("1.2.1 理论意义", "h2"),
    (
        "本研究把运动生物力学中的支撑、重心转移、关节角度和动作时序分析，与教育心理学中的观察学习、自我效能、认知负荷和反馈渐隐原则结合，用同一教学实验考察“动作怎么完成”与“学生如何学会”两个层面，有助于丰富体操复合技能数字化反馈的体育学解释。",
        "body",
    ),
    ("1.2.2 实践意义", "h2"),
    (
        "普通手机具有成本低、便携和反馈及时的优势。若在严格的保护帮助和教师审核下使用，可为班级教学增加可回看、可比较的过程证据，帮助学生识别自身感觉与实际动作的差异，也帮助教师进行分层指导、形成性评价和课后反思。研究结果可为体育教育专业体操课程及学校体育中的技巧类教材提供低成本辅助方案。",
        "body",
    ),
    ("1.2.3 育人意义", "h2"),
    (
        "倒立前滚翻学习不仅涉及技术达成，也涉及克服倒置恐惧、遵守保护规则、同伴协作和承担自我安全责任。通过“先自评—看证据—再练习”的过程，可促进学生形成反思意识和自主学习能力；同时坚持技术服务于教学、数据服务于学生发展的原则，避免以单一分数标签化学生。",
        "body",
    ),
]


REVIEW_PARAGRAPHS = [
    ("国内外研究现状及发展趋向：", "title"),
    ("2.1 倒立前滚翻的技术结构与教学难点", "h1"),
    (
        "体操教材通常将倒立前滚翻视为倒立技术与前滚翻技术的组合与迁移。其教学基础包括手倒立、前滚翻、蹬摆成倒立、屈臂低头和团身滚动。按照动作任务可划分为准备与蹬摆、手撑成倒立、倒立控制、屈臂低头团身、滚动与起立五个阶段。初学者的错误往往不是单一关节问题，而是力量、柔韧、空间知觉、恐惧反应和阶段衔接共同作用的结果。例如，蹬摆不足会使重心不能越过手的支撑区域；塌肩屈肘会降低支撑稳定性；低头过早可能破坏倒立线，过晚又可能使滚翻衔接受阻；团身不紧会增大转动半径并使滚动不连贯。传统体操教学因此强调分解练习、诱导练习、保护帮助和由易到难的技能迁移[2]。",
        "body",
    ),
    (
        "现有倒立前滚翻教学研究多以教学经验总结、错误动作分析和教法改进为主，常见手段包括墙面辅助倒立、斜坡垫滚翻、标志线控制手脚位置、同伴保护和连续动作练习。这些方法具有较强的专项实践价值，但对学习过程中的动作变化、反馈剂量和保持效果报告不足，也较少把体操教师评分与可量化的运动学证据结合。",
        "body",
    ),
    ("2.2 运动生物力学对体操教学评价的启示", "h1"),
    (
        "运动生物力学能够把教师观察到的“塌肩”“身体不直”“滚动不圆”进一步转化为可讨论的支撑结构、关节角度、重心相对支撑面的位置和动作时序问题。人体处于倒立支撑时，双手构成主要支撑基础，腕—肘—肩—躯干需要形成有效的承重链；肩带主动上提和肘关节接近伸直有助于稳定支撑，躯干与下肢的左右偏斜会改变重心投影。由倒立转入滚翻时，外力条件和人体转动惯量同时变化，主动屈臂、低头、含胸与屈髋应在适当时机协调发生。移动端可观察的肘、髋、膝角度、躯干倾斜、手间距和对称性虽不能完整描述动力学机制，却可作为教学中的外显线索。",
        "body",
    ),
    (
        "标记点式三维动作捕捉和测力台仍是高精度运动生物力学研究的重要工具，但设备昂贵、场地要求高，与日常体操课堂存在距离。单摄像机无标记动作分析提高了可及性，也带来透视缩短、遮挡、服装、光照和拍摄方位敏感等误差。既往研究表明，单摄像机系统在部分矢状面关节角任务中具有应用潜力，但不同动作、不同关节和不同视角的误差并不一致[16-18]。因此，本研究将移动端指标定位为形成性教学证据，并通过固定机位、全身入镜、人工二维分析对照和教师评分校验来界定其可靠范围。",
        "body",
    ),
    ("2.3 反馈、观察学习与动作学习自我效能研究", "h1"),
    (
        "动作技能学习中的反馈可分为结果反馈和动作过程反馈。倒立前滚翻的教学目标不仅是“是否完成”，更在于支撑、倒立、滚翻和起立的技术质量，因此更需要指向动作过程的反馈。体育课反馈研究的系统综述与元分析总体支持反馈对运动技能学习的促进作用，但不同反馈形式、内容、频率和学习阶段的效果并不完全一致[10-12]。增强视觉反馈能够让学生看到自身动作与标准动作的差异，教师的口头提示则能把差异转化为专项练习要求；二者结合比单纯给出总分更符合体操教学需要。",
        "body",
    ),
    (
        "社会认知理论认为，成功经验、替代经验、言语劝导和情绪状态共同影响自我效能[8]。对倒置动作存在担忧的初学者，如果只看到低分或大量错误提示，可能降低胜任感；如果能够在保护条件下观察到自身某一阶段的具体改进，则更容易形成可控感。因此，程序反馈需要采用描述性、可执行和鼓励性的语言，先指出进步，再聚焦最关键的1—3个问题。",
        "body",
    ),
    (
        "认知负荷理论提示，学习者的工作记忆容量有限[14]。复杂技能早期若同时呈现多条关节数据和多种纠错要求，可能挤占对身体感觉和安全线索的注意资源。动作学习研究也提醒，过高频率的外部反馈可能产生依赖，离开设备后保持效果下降[7,13]。为此，本研究采用阶段化、限量和渐隐式反馈：前期由教师指定反馈重点，中期让学生先自评再查看反馈，后期由学生按需请求反馈，并设置无反馈保持测试。",
        "body",
    ),
    ("2.4 学校体育数字化与移动端机器视觉研究", "h1"),
    (
        "《义务教育体育与健康课程标准（2022年版）》把基本运动技能、体能和专项运动技能列为课程内容，强调运动能力、健康行为和体育品德的协调发展[1]。学校体育中的数字技术应服务于真实运动实践和因材施教，而不能把课堂简化为设备操作或数据排名。对于体操类内容，数字工具的价值主要体现在帮助学生观察难以凭即时感觉把握的身体姿态，支持教师进行形成性评价，并保留学习过程证据。",
        "body",
    ),
    (
        "近年来人体姿态估计由实验室逐步走向手机端。BlazePose等轻量模型可从单人图像或视频中输出33个人体关键点，为实时运动姿态跟踪提供了技术条件[15,19]；低成本智能手机动作分析也正在步态、体能训练和运动筛查中开展验证[17-18]。现有研究更多聚焦算法精度、简单健身动作或康复任务，对包含倒置、快速遮挡和支撑转换的体操复合动作研究较少。",
        "body",
    ),
    ("2.5 现有研究不足与发展趋势", "h1"),
    ("1）研究对象方面，机器视觉运动评价多集中于步态、深蹲、举臂等较稳定动作，对倒立前滚翻这类倒置、快速且存在遮挡的体操技能验证不足。", "list"),
    ("2）评价内容方面，部分系统重动作分类或总分，较少以体操技术阶段、教学要点和安全要求组织反馈。", "list"),
    ("3）研究设计方面，技术可行性研究较多，体育课堂中的对照实验、保持测试以及学生心理体验研究相对不足。", "list"),
    ("4）教学关系方面，容易出现“技术替代教师”的叙事，忽视教师示范、保护帮助、课堂组织和伦理责任。", "list"),
    (
        "未来的发展应是教师、学生与技术协同：由体育专家定义动作阶段和阈值，算法提供低成本、可回看的相对运动学信息，教师结合身体素质、恐惧程度和实际动作进行解释，学生在逐渐减少外部反馈的过程中形成稳定的动作表象与自我调节能力。本研究据此提出“专家建模—课堂辅助—学生自评—教师复核—反馈渐隐—保持检验”的应用路径。",
        "body",
    ),
]


METHOD_PARAGRAPHS = [
    ("研究方法：", "title"),
    ("3.1 研究对象", "h1"),
    (
        "研究对象为移动端机器视觉辅助反馈在倒立前滚翻教学中的应用效果。拟采用整群抽样，从某高校体育教育专业体操普修课中招募48名学生，按自然教学班分为实验组和对照组，每组约24人。纳入条件为：自愿参加并签署知情同意；无近期腕、肘、肩、颈、腰和下肢急性损伤；能够独立完成前滚翻，并在教师保护下完成靠墙手倒立基础练习。排除条件为：存在不适宜倒置练习的健康问题；缺课超过总课时20%；研究期间发生影响训练的伤病。正式样本量将在实验前依据主要结局、预期中等效应、α=0.05和检验效能0.80进行先验估算，并预留约15%的脱落量。",
        "body",
    ),
    ("3.2 研究思路与研究假设", "h1"),
    (
        "本研究以体育教学效果为主线，先由体操专家建立动作评价指标和反馈规则，再对移动端指标进行教学场景下的可靠性校验，最后开展8周准实验。两组由同一教师授课，教学目标、课时、准备活动、保护帮助、练习次数和考核要求保持一致。对照组接受常规讲解示范、教师反馈与等时长普通视频回放；实验组在相同教学基础上使用带骨架、阶段标签和关键偏差提示的移动端反馈。",
        "body",
    ),
    ("H1：实验组的倒立前滚翻技术总分及支撑、倒立、滚翻衔接等分项成绩在后测和保持测试中优于对照组。", "list"),
    ("H2：实验组在肘关节伸展、髋膝控制、躯干倾斜、左右对称性和阶段时序方面相对标准模板的偏差下降更明显。", "list"),
    ("H3：合理限量和渐隐的机器视觉反馈能够提高学生的动作学习自我效能与错误识别能力，且不会造成不可接受的额外认知负荷。", "list"),
    ("H4：移动端部分粗粒度运动学指标与人工二维视频分析及专家技术评分具有可接受的一致性，但在倒置遮挡和快速转换阶段存在明确误差边界。", "list"),
    ("3.3 文献资料法", "h1"),
    (
        "以中国知网、万方、Web of Science、PubMed和Google Scholar为主要数据库，检索“倒立前滚翻、体操教学、动作反馈、运动技能学习、自我效能、认知负荷、机器视觉、人体姿态估计、markerless pose estimation、gymnastics teaching、augmented feedback”等关键词。梳理体操技术结构、动作学习理论、学校体育数字化和单目姿态估计效度研究，为指标选择、干预设计和结果解释提供依据。",
        "body",
    ),
    ("3.4 专家访谈与德尔菲法", "h1"),
    (
        "拟邀请7—9名具有副高级及以上职称或国家级体操裁判/高级教练资质的体操教学、运动生物力学和体育教学专家进行两轮咨询。专家对动作阶段、技术要点、常见错误、危险信号、评分权重和反馈语句进行5级重要性评价，并提出修改意见。采用均值、变异系数、满分率和Kendall协调系数描述意见集中程度；对存在争议的指标由研究团队结合教材、视频和项目可检测性再次论证。最终形成100分制教师评价量表和程序规则库。",
        "body",
    ),
    ("3.5 倒立前滚翻动作阶段与辅助指标", "h1"),
]


METHOD_AFTER_STAGE_TABLE = [
    (
        "标准模板拟由3名具备体操专项背景的示范者各完成5次动作，经专家评分选取技术质量高且无遮挡的片段。模板生成器逐帧提取姿态关键点，按肩宽或髋宽进行身体尺度归一化，由专家在时间轴上确认关键阶段、标准范围和纠错阈值。移动端实时采集学生动作，将当前特征序列与模板通过动态时间规整对齐，并按阶段触发规则。程序每次最多显示3条建议；涉及头颈安全、支撑失稳或超出识别范围时，只提示停止练习并由教师处理，不作自动技术判定。",
        "body",
    ),
    ("3.6 移动端测量一致性与应用边界检验", "h1"),
    (
        "在正式实验前选取约12名非正式样本学生，按统一机位完成倒立前滚翻。手机固定于动作矢状面侧方约3—4 m、镜头高度约1.0—1.2 m，确保全身、垫面和手脚接触区域完整入镜；记录分辨率、实际采样帧率、光照和服装条件。随机抽取不少于20段有效视频，由两名经过培训的观察者使用Kinovea进行关键帧和二维关节角人工测量，并与程序输出比较。",
        "body",
    ),
    ("主要报告平均绝对误差、组内相关系数ICC、Bland—Altman一致性界限和阶段识别准确率；对教师技术评分报告3名评分者的ICC和内部一致性。若某一指标一致性不足，则不纳入主要效果分析，只作为探索性描述。该检验不把人工二维视频当作三维金标准，也不把姿态估计结果解释为关节载荷或损伤诊断。", "body"),
    ("3.7 教学实验法", "h1"),
    ("3.7.1 实验设计", "h2"),
    (
        "采用前测—后测—保持测试的准实验设计，干预8周，共16课时。第1周完成基线问卷、专项基础能力和倒立前滚翻前测；第2—7周实施教学；第8周进行后测；停止机器视觉反馈1周后进行保持测试。测试视频去除组别信息，由3名体操教师按统一量表独立评分。",
        "body",
    ),
    ("3.7.2 教学内容与负荷控制", "h2"),
    (
        "教学遵循体操技能形成规律和循序渐进原则：先发展腕肩支撑、核心控制和滚翻基础，再进行靠墙倒立、蹬摆成倒立、斜坡垫屈臂滚翻、保护下完整动作，最后过渡到独立完成。每课均安排专项热身、腕肩颈部准备、主练习、放松与反思。两组采用相同教案、同一授课教师和同等练习次数；记录出勤、有效尝试次数、教师个别指导时间和不良事件，以控制教学暴露差异。",
        "body",
    ),
    ("3.7.3 反馈方案", "h2"),
    (
        "实验组在固定反馈站完成视频采集。第1—2周每2次尝试查看一次反馈，由教师指定一个阶段；第3—5周每3次尝试查看一次，学生先口头自评；第6—8周改为学生按需请求且每课不超过3次，形成反馈渐隐。反馈顺序为“完成情况—主要差异—专项练习”，避免只给总分。对照组在同一时段观看未经骨架和指标标注的本人成套视频，并接受常规教师反馈，以控制额外观看时间。大语言模型生成建议不纳入主要干预，正式反馈仅使用专家审核的规则库，保证内容一致和可追溯。",
        "body",
    ),
    ("3.8 测试指标", "h1"),
    ("1）主要结局：倒立前滚翻技术总分（100分）及准备蹬摆、手撑成倒立、倒立控制、滚翻衔接、起立稳定五个分项；后测和1周保持测试为重点。", "list"),
    ("2）运动学指标：肘、髋、膝关节角度及相对模板偏差，躯干前倾/侧倾，手间距归一化值，肩髋水平误差，上下肢左右对称误差，关键阶段持续时间和时序偏差。", "list"),
    ("3）教学过程指标：有效练习次数、反馈查看次数、教师个别指导时间、程序有效识别率、因遮挡或出框产生的无效记录率。", "list"),
    ("4）心理与学习体验指标：任务特定动作学习自我效能、错误识别准确率、9级主观心理努力评分及实验组使用体验访谈。自编条目须经专家审查和小样本预测，报告Cronbach's α。", "list"),
    ("5）基础与安全指标：腕肩柔韧、上肢支撑能力、核心控制、前滚翻和靠墙倒立基础，训练中疼痛、头晕、恐惧退出及其他不良事件。", "list"),
    ("3.9 问卷调查与访谈法", "h1"),
    (
        "依据自我效能理论编制6—8个与倒立前滚翻具体任务相对应的条目，如“我能在保护下保持手臂支撑稳定”“我能判断自己低头团身的时机”。采用5级评分，不以一般运动自信替代专项自我效能。实验后从实验组按技术进步程度抽取高、中、低各若干名学生进行半结构访谈，了解反馈是否易懂、何时最有帮助、是否造成依赖或紧张，以及他们如何把程序提示转化为身体练习。",
        "body",
    ),
    ("3.10 数理统计法", "h1"),
    (
        "使用R或SPSS进行统计。先进行缺失值、异常值、正态性和方差齐性检查，描述两组基线特征。主要结局优先采用线性混合模型，固定效应包括组别、时间及组别×时间交互，个体设为随机效应；必要时以基线专项能力、性别和有效练习次数作为协变量。报告估计差、95%置信区间、p值和效应量，不仅依据显著性判断。多个运动学指标采用Benjamini—Hochberg方法控制假发现率；非正态数据采用稳健或非参数方法。程序指标与专家评分使用Pearson或Spearman相关，并结合一致性分析，避免以相关代替一致。",
        "body",
    ),
    ("3.11 伦理与安全控制", "h1"),
    (
        "研究开始前履行学校伦理审批和知情同意程序。所有完整动作必须在合格体操教师组织下、于规范体操垫上完成，按学习水平安排保护帮助；未达到前滚翻和靠墙倒立基础者不得直接进入完整动作。出现腕肩颈疼痛、头晕、明显恐惧或支撑失控时立即停止。程序反馈不用于伤病诊断和独立安全决策。视频采用编码编号，本地加密保存，分析时尽量不保留面部信息；仅研究团队可访问，保存期限届满后按伦理要求删除。",
        "body",
    ),
    ("3.12 研究质量控制", "h1"),
    ("1）同一教师、统一教案、统一测试机位和统一评分量表；测试视频随机编号并实施评分者盲法。", "list"),
    ("2）在正式实验前完成专家咨询、评分者培训、程序校验和小样本预实验，根据无效识别情况调整机位与规则。", "list"),
    ("3）记录脱落、缺课、异常值、程序失败和不良事件，保留原始视频、评分表与分析代码，保证研究可追溯。", "list"),
    ("4）预先确定主要结局和统计方案，探索性运动学结果与验证性结论分开报告。", "list"),
    ("4 预期结果", "h1"),
    ("4.1 形成经体操专家论证的倒立前滚翻五阶段技术评价量表、移动端模板和纠错规则库。", "list"),
    ("4.2 明确手机单目机器视觉在倒立前滚翻中的可用指标、典型误差和拍摄条件，为其是否适合课堂形成性评价提供证据。", "list"),
    ("4.3 预期实验组在后测和保持测试的技术总分、关键阶段衔接与错误识别能力方面获得更大改善；同时检验这种优势是否具有实际效应量，而非预设必然显著。", "list"),
    ("4.4 预期阶段化、限量和渐隐反馈能够增强动作学习自我效能，并把认知负荷控制在可接受范围；若出现设备依赖或信息过载，将据此提出限制条件。", "list"),
    ("4.5 提炼“教师主导—专家规则—学生自评—技术反馈—教师复核—反馈渐隐”的课堂应用流程，形成可供体育教师使用的操作建议。", "list"),
    ("5 研究创新点", "h1"),
    ("1）研究重心由算法准确率转向体育教学效果，把移动端程序置于体操教师主导的教学流程中。", "list"),
    ("2）把倒立前滚翻的生物力学阶段、常见错误和教学语言转化为可解释的动作模板，而非仅输出不可解释的总分。", "list"),
    ("3）同时考察技术成绩、运动学偏差、保持效果、自我效能和认知负荷，兼顾“学会动作”与“学会学习”。", "list"),
    ("4）主动设置单目视觉边界、普通视频等时对照和反馈渐隐机制，提高研究的教学真实性与结论谨慎性。", "list"),
    ("6 研究局限", "h1"),
    (
        "本研究为单校准实验，样本规模和课程条件可能限制外推；单目摄像存在遮挡和深度误差，不能替代实验室三维运动学与动力学测量；自然班分组可能产生选择偏倚；教师无法完全盲法，技术使用的新奇效应也可能影响学习体验。研究将通过基线控制、评分者盲法、保持测试、过程记录和谨慎解释降低上述影响。",
        "body",
    ),
    ("参考文献：", "title"),
]


REFERENCES = [
    "[1] 教育部. 义务教育体育与健康课程标准（2022年版）[S]. 北京: 北京师范大学出版社, 2022.",
    "[2] 童昭岗. 体操[M]. 北京: 高等教育出版社, 2010.",
    "[3] 潘绍伟, 于可红. 学校体育学[M]. 3版. 北京: 高等教育出版社, 2015.",
    "[4] 张力为, 毛志雄. 体育科学常用心理量表评定手册[M]. 北京: 北京体育大学出版社, 2004.",
    "[5] Winter D A. Biomechanics and Motor Control of Human Movement[M]. 4th ed. Hoboken: Wiley, 2009.",
    "[6] Knudson D. Fundamentals of Biomechanics[M]. 2nd ed. New York: Springer, 2007.",
    "[7] Schmidt R A, Lee T D. Motor Control and Learning: A Behavioral Emphasis[M]. 6th ed. Champaign: Human Kinetics, 2019.",
    "[8] Bandura A. Self-Efficacy: The Exercise of Control[M]. New York: W. H. Freeman, 1997.",
    "[9] Hattie J, Timperley H. The power of feedback[J]. Review of Educational Research, 2007, 77(1): 81-112. DOI:10.3102/003465430298487.",
    "[10] Sigrist R, Rauter G, Riener R, et al. Augmented visual, auditory, haptic, and multimodal feedback in motor learning: A review[J]. Psychonomic Bulletin & Review, 2013, 20(1): 21-53. DOI:10.3758/s13423-012-0333-8.",
    "[11] Zhou Y, Shao W D, Wang L. Effects of feedback on students' motor skill learning in physical education: A systematic review[J]. International Journal of Environmental Research and Public Health, 2021, 18(12): 6281. DOI:10.3390/ijerph18126281.",
    "[12] Han Y, Syed Ali S K B, Ji L. Feedback for promoting motor skill learning in physical education: A trial sequential meta-analysis[J]. International Journal of Environmental Research and Public Health, 2022, 19(22): 15361. DOI:10.3390/ijerph192215361.",
    "[13] Wulf G, Shea C H. Principles derived from the study of simple skills do not generalize to complex skill learning[J]. Psychonomic Bulletin & Review, 2002, 9(2): 185-211. DOI:10.3758/BF03196276.",
    "[14] Sweller J. Cognitive load during problem solving: Effects on learning[J]. Cognitive Science, 1988, 12(2): 257-285. DOI:10.1207/s15516709cog1202_4.",
    "[15] Bazarevsky V, Grishchenko I, Raveendran K, et al. BlazePose: On-device real-time body pose tracking[C]//CVPR Workshop on Computer Vision for Augmented and Virtual Reality. 2020. arXiv:2006.10204.",
    "[16] Schmitz A, Ye M, Shapiro R, et al. Accuracy and repeatability of joint angles measured using a single camera markerless motion capture system[J]. Journal of Biomechanics, 2014, 47(2): 587-591. DOI:10.1016/j.jbiomech.2013.11.031.",
    "[17] Uhlrich S D, Falisse A, Kidziński Ł, et al. OpenCap: 3D human movement dynamics from smartphone videos[J]. PLoS Computational Biology, 2023, 19(10): e1011462. DOI:10.1371/journal.pcbi.1011462.",
    "[18] D'Antonio E, Taborri J, Palermo E, et al. Development of a robust, simple, and affordable human gait analysis system using bottom-up pose estimation with a smartphone camera[J]. Frontiers in Physiology, 2021, 12: 784865. DOI:10.3389/fphys.2021.784865.",
    "[19] Grishchenko I, Bazarevsky V, Zanfir A, et al. BlazePose GHUM Holistic: Real-time 3D human landmarks and pose estimation[EB/OL]. 2022. arXiv:2206.11678.",
    "[20] Gittoes M J R, Irwin G. Biomechanical approaches to understanding the potentially injurious demands of gymnastic-style impact landings[J]. Sports Medicine, Arthroscopy, Rehabilitation, Therapy & Technology, 2012, 4(1): 4. DOI:10.1186/1758-2555-4-4.",
    "[21] Marinšek M. Basic landing characteristics and their application in artistic gymnastics[J]. Science of Gymnastics Journal, 2010, 2(2): 59-67.",
    "[22] Fédération Internationale de Gymnastique. Men's Artistic Gymnastics Code of Points 2025-2028[S]. Lausanne: FIG, 2024.",
    "[23] Google. ML Kit Pose Detection: Detect poses with 33 landmarks on Android[EB/OL]. https://developers.google.com/ml-kit/vision/pose-detection/android, 2026-08-10.",
    "[24] 肖晓飞, 李旭鸿, 郝卫亚. 体操自由操落地双侧下肢生物力学对称性研究[J]. 应用力学学报, 2022, 39(2): 247-254.",
]


STAGE_ROWS = [
    ("准备与蹬摆", "上体前移，双手主动撑垫；蹬地与摆腿协调，使重心向手支撑区移动。", "手间距、腕高于肩相对值、髋膝角、左右摆动对称。", "手撑位置稳定后再主动蹬摆，避免只抬腿不移重心。"),
    ("手撑成倒立", "肩带主动上提，肘关节伸直，髋部继续上送。", "平均肘角、髋角、肩髋水平误差、躯干侧倾。", "把肩推高、手臂撑直，使髋部越过手的支撑区域。"),
    ("倒立控制", "身体轴线尽量伸展，短暂控制方向，为滚翻转换创造条件。", "躯干前倾/侧倾、髋膝伸展、上下肢对称性。", "先把身体拉长并控制左右偏斜，再进入低头团身。"),
    ("屈臂低头团身", "屈臂、低头、含胸与屈髋衔接，避免头顶直接触垫。", "肘髋膝角变化、阶段峰值时序、与模板的局部偏差。", "屈臂和低头要连贯，后脑—肩背依次滚动。"),
    ("滚动与起立", "保持圆背与团身，重心连续前移，双脚着垫后伸展起立。", "足间距、躯干倾斜、左右对称、结束稳定性。", "团身贴紧，脚落到重心下方后再伸展站稳。"),
]


def populate_paragraphs(cell, paragraphs):
    clear_cell(cell)
    for text, kind in paragraphs:
        add_para(cell, text, kind=kind)


def set_repeat_table_header(row):
    tr_pr = row._tr.get_or_add_trPr()
    tbl_header = OxmlElement("w:tblHeader")
    tbl_header.set(qn("w:val"), "true")
    tr_pr.append(tbl_header)


def insert_page_break_before_table(table):
    paragraph = OxmlElement("w:p")
    run = OxmlElement("w:r")
    page_break = OxmlElement("w:br")
    page_break.set(qn("w:type"), "page")
    run.append(page_break)
    paragraph.append(run)
    table._tbl.addprevious(paragraph)


def build(reference: Path, output: Path):
    shutil.copy2(reference, output)
    doc = Document(output)

    # Update only the cover form date. Administrative identities and exact title remain unchanged.
    for paragraph in doc.paragraphs:
        if "填表" in paragraph.text and "年" in paragraph.text:
            for run in paragraph.runs:
                run.text = ""
            run = paragraph.add_run("2026年 8 月 10 日填表")
            set_run_font(run, size=12, bold=False)
            break

    populate_paragraphs(doc.tables[0].cell(0, 0), PURPOSE_PARAGRAPHS)
    populate_paragraphs(doc.tables[1].cell(0, 0), REVIEW_PARAGRAPHS)

    method_cell = doc.tables[2].cell(0, 0)
    populate_paragraphs(method_cell, METHOD_PARAGRAPHS)
    stage_headers = ["动作阶段", "体操教学要点", "移动端可观测指标", "反馈示例"]
    stage_widths = [Inches(0.85), Inches(1.65), Inches(1.55), Inches(1.55)]
    add_compact_table(
        method_cell,
        stage_headers,
        STAGE_ROWS[:4],
        stage_widths,
    )
    continuation = add_para(method_cell, "", kind="body")
    continuation.add_run().add_break(WD_BREAK.PAGE)
    add_compact_table(method_cell, stage_headers, STAGE_ROWS[4:], stage_widths)
    add_para(method_cell, "表1 倒立前滚翻阶段、教学要点与辅助指标", kind="center", size=10.5)
    for text, kind in METHOD_AFTER_STAGE_TABLE:
        add_para(method_cell, text, kind=kind)
    for ref in REFERENCES:
        add_para(method_cell, ref, kind="reference")

    # Stage schedule: retain institutional title/header rows, replace the editable row.
    schedule = doc.tables[3]
    stage_content = (
        "一、文献与方案准备\n"
        "1.系统梳理体操教学、运动生物力学、动作学习与机器视觉研究；\n"
        "2.完成研究框架、主要结局、样本量估算和伦理材料。\n\n"
        "二、指标与预实验\n"
        "1.开展专家咨询，形成技术评分量表、动作阶段和反馈规则；\n"
        "2.制作倒立前滚翻模板，完成评分者培训和程序一致性检验；\n"
        "3.根据预实验调整机位、阈值和教学流程。\n\n"
        "三、教学实验与数据采集\n"
        "1.完成前测、8周教学干预、后测和保持测试；\n"
        "2.持续记录练习次数、反馈次数、识别失败和不良事件；\n"
        "3.完成问卷与访谈资料收集。\n\n"
        "四、统计分析与论文撰写\n"
        "1.完成数据清理、一致性分析和主要效果检验；\n"
        "2.撰写论文，依据导师和专家意见修改；\n"
        "3.完成预答辩与正式答辩。"
    )
    stage_dates = (
        "一、2026.08—2026.10\n文献综述、方案设计与伦理准备\n\n"
        "二、2026.11—2027.01\n专家咨询、模板制作与预实验\n\n"
        "三、2027.02—2027.04\n教学实验、后测与保持测试\n\n"
        "四、2027.05—2027.06\n统计分析、论文撰写与答辩"
    )
    stage_notes = "开题\n\n预实验\n\n归档\n\n答辩"
    for col, text in enumerate((stage_content, stage_dates, stage_notes)):
        cell = schedule.cell(2, col)
        clear_cell(cell)
        for idx, block in enumerate(text.split("\n")):
            if col == 2:
                p = add_para(cell, block, kind="center", size=10)
                p.paragraph_format.line_spacing = 1.2
                continue
            kind = "h2" if block.startswith(("一、", "二、", "三、", "四、")) else "body"
            p = add_para(cell, block, kind=kind, size=10.5, bold=kind == "h2")
            if kind == "body":
                p.paragraph_format.first_line_indent = None
                p.paragraph_format.line_spacing = 1.2
        cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.TOP
        set_cell_margins(cell, top=60, start=100, bottom=60, end=100)
    set_repeat_table_header(schedule.rows[1])

    # Measures and budget.
    measures = doc.tables[4].cell(0, 0)
    clear_cell(measures)
    add_para(measures, "主要措施（实验规模、经费概算、主要仪器型号数量等）：", kind="title")
    add_para(measures, "1 实验规模与场地", kind="h1")
    add_para(measures, "拟招募48名体育教育专业学生，分为实验组和对照组，每组约24人；完成前测、8周16课时教学、后测及1周保持测试。实验在学校体操馆进行，使用规范技巧垫、保护垫和墙面辅助区，由具备体操教学经验的教师统一授课和保护。", kind="body")
    add_para(measures, "2 主要仪器与软件", kind="h1")
    add_compact_table(
        measures,
        ["工具/资源", "数量或型号", "用途"],
        [
            ("Android智能手机", "2部（借用，支持30 fps录像）", "固定侧面机位采集动作视频与移动端姿态关键点"),
            ("手机三脚架", "2个", "统一镜头高度、距离和拍摄方向"),
            ("体操垫与保护垫", "场馆现有", "倒立前滚翻教学、保护帮助与安全缓冲"),
            ("移动端动作采集程序", "Gym Motion Capture 1套", "模板导入、关键点提取、阶段对齐、反馈和学习记录"),
            ("动作模板生成器", "Motion Template Studio 1套", "制作倒立前滚翻标准模板、阶段与专家规则"),
            ("Kinovea", "开源软件1套", "抽样视频的人工二维角度与关键帧复核"),
            ("R/SPSS", "1套", "一致性、混合模型、效应量和问卷分析"),
            ("加密存储设备", "1个", "研究视频、评分表和分析数据备份"),
        ],
        [Inches(1.65), Inches(1.65), Inches(2.45)],
    )
    add_para(measures, "3 安全与质量保障", kind="h1")
    add_para(measures, "正式实验前完成伦理审批、健康筛查、保护帮助培训和小样本预实验；同一教师授课、统一教案与机位；三名专家盲评；研究视频编码保存；出现疼痛、头晕、明显恐惧或支撑失控立即停止。程序只作教学辅助，不用于医学诊断或独立安全决策。", kind="body")
    add_para(measures, "经费预算：", kind="title")
    budget_rows = [
        ("1", "文献与打印费", "300元", "检索、问卷、评分表及论文材料"),
        ("2", "拍摄与存储耗材", "600元", "三脚架、存储介质、数据备份"),
        ("3", "体操保护耗材", "700元", "垫面标志、护腕、消毒与小型保护用品"),
        ("4", "专家咨询与评分材料", "600元", "专家咨询、评分者培训与资料整理"),
        ("5", "交通与联络费", "400元", "专家访谈、场地协调与资料往返"),
        ("6", "机动费用", "400元", "设备维修、补充耗材及不可预见支出"),
        ("", "合计", "3000元", "尽量使用学校现有场地、手机和软件"),
    ]
    add_compact_table(
        measures,
        ["序号", "开支项目", "金额", "说明"],
        budget_rows,
        [Inches(0.45), Inches(1.35), Inches(0.8), Inches(3.15)],
    )

    # Consistent cell padding for editable outer tables.
    for table_index in range(5):
        for row in doc.tables[table_index].rows:
            for cell in row.cells:
                set_cell_margins(cell, top=80, start=120, bottom=80, end=120)

    # Keep the schedule heading and the institutional review form with their content.
    insert_page_break_before_table(doc.tables[3])
    insert_page_break_before_table(doc.tables[5])

    doc.core_properties.title = "移动端机器视觉在体操教学中的应用研究——以倒立前滚翻为例"
    doc.core_properties.subject = "体育教育专业研究生科研论文工作计划"
    doc.core_properties.keywords = "体操教学; 倒立前滚翻; 机器视觉; 运动生物力学; 动作反馈"
    doc.save(output)


def main():
    reference = Path(sys.argv[1])
    output = Path(sys.argv[2])
    build(reference, output)
    print(output)


if __name__ == "__main__":
    main()
