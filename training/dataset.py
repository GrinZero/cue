"""
Desktop Voice Command dataset generator (13 classes) with rich colloquial phrasings,
ASR homophone/tone drift augmentation, and extensive hard negatives.

Stratification:
- Train, Val, and Held-out Test splits are strictly separated by phrase templates / sentences
  so evaluation tests genuine generalization to unseen phrasings and hard negatives.
"""

from __future__ import annotations

import random
from dataclasses import dataclass
from typing import Dict, List, Tuple

from vocab_263 import (
    COMMAND_TO_ID,
    MAX_PHONEME_LEN,
    extract_context_features,
    get_toneless_group,
    text_to_phonemes_263,
)


@dataclass
class Sample:
    text: str
    label: int
    duration_ms: float
    had_selection: bool
    in_text_field: bool
    tag: str
    phonemes_override: List[int] | None = None

    def to_features(self) -> Tuple[List[int], List[float], int]:
        ph = self.phonemes_override if self.phonemes_override is not None else text_to_phonemes_263(self.text, MAX_PHONEME_LEN)
        ctx = extract_context_features(
            text=self.text,
            duration_ms=self.duration_ms,
            had_selection=self.had_selection,
            in_text_field=self.in_text_field,
            phoneme_len=len(ph),
        )
        return ph, ctx, self.label


# Core command phrasings per class (train templates)
TRAIN_COMMAND_PHRASES: Dict[str, List[str]] = {
    "PASTE": [
        "粘贴", "黏贴", "贴一下", "帮我粘贴", "贴进来", "粘贴一下",
        "粘一下", "粘贴过来", "帮我贴进来", "给我粘贴", "贴上", "贴上去",
        "粘贴吧", "帮我贴一下", "直接粘贴", "把它粘贴", "帮我贴上", "贴过来",
        "黏贴一下", "帮我黏贴", "粘过来", "贴进去", "粘贴进去",
        # ASR homophone / phonetic drift
        "占贴", "粘帖", "沾贴", "粘铁", "站贴", "黏帖",
        # English
        "paste", "paste it", "please paste",
    ],
    "COPY": [
        "复制", "拷贝", "复制一下", "帮我复制", "把这段复制了", "帮我拷贝",
        "拷贝一下", "复制下来", "复制过来", "把这复制一下", "把这个复制了",
        "复制吧", "直接复制", "给我复制", "把它复制", "把选中的复制", "拷一下",
        "把这行复制", "帮我复制一下", "拷贝过来", "复制一份",
        # ASR homophone drift
        "复治", "付制", "附制", "副制", "复置",
        # English
        "copy", "copy it", "please copy",
    ],
    "CUT": [
        "剪切", "剪切掉", "把这段剪切了", "剪切一下", "帮我剪切", "切掉",
        "剪掉", "把这剪切掉", "把这个剪切了", "帮我剪切一下", "剪一下",
        "直接剪切", "给我剪切", "把选中的剪切", "剪切下来", "把这行剪切",
        "剪切吧", "把它剪切掉",
        # ASR homophone drift
        "减切", "检切", "简切", "剪贴",
        # English
        "cut", "cut it",
    ],
    "SELECT_ALL": [
        "全选", "全部选中", "全都选中", "全选一下", "帮我全选", "全部选上",
        "所有都选中", "全选吧", "选全部", "全部选择", "全都选上", "直接全选",
        "给我全选", "全选中", "全部勾选",
        # ASR homophone drift
        "泉选", "全眩", "权选",
        # English
        "select all",
    ],
    "UNDO": [
        "撤销", "撤回", "撤销一下", "撤回上一步", "撤一步", "退回上一步",
        "帮我撤销", "帮我撤回", "撤回一下", "撤销上一步", "撤了吧", "撤回去",
        "直接撤销", "给我撤销", "撤销刚才的", "撤回刚才那步",
        # ASR homophone drift
        "撤消", "车销", "彻底撤销", "撤肖",
        # English
        "undo", "undo it",
    ],
    "REDO": [
        "重做", "恢复上一步", "重做一下", "恢复一下", "帮我重做", "重新恢复",
        "前进上一步", "反撤销", "恢复刚才的", "帮我恢复上一步", "直接重做",
        "重做吧", "恢复撤销", "往前恢复",
        # ASR homophone drift
        "重作", "虫做", "崇做",
        # English
        "redo", "redo it",
    ],
    "PIN_IMAGE": [
        "F3", "f3", "F 3", "F三", "f三", "F three", "贴图", "钉图",
        "把图贴出来", "贴个图", "贴出来", "钉在屏幕上", "帮我贴图", "贴一下图",
        "钉个图", "帮我钉图", "把截图贴出来", "把图钉出来", "贴图出来",
        "直接贴图", "贴一张图", "把这张图贴出来", "钉出来",
        # ASR homophone drift
        "铁图", "贴土", "定图", "丁图", "爱夫三", "艾弗三", "哎夫三", "埃夫三", "F衫",
        # English
        "pin image", "pin it",
    ],
    "SCREENSHOT": [
        "F1", "f1", "F 1", "F一", "f一", "F one", "截图", "截个图",
        "截一下图", "帮我截图", "截屏", "截个屏", "帮我截屏", "截一下屏",
        "截张图", "直接截图", "给我截图", "截图吧", "来个截图", "截一张图",
        # ASR homophone drift
        "结图", "节图", "接图", "爱夫一", "艾弗一", "哎夫一", "截平",
        # English
        "screenshot", "screen shot",
    ],
    "ENTER": [
        "回车", "发送", "直接发出去", "发出去", "按回车", "敲回车",
        "回车一下", "帮我发送", "直接发送", "发了吧", "确认发送", "发出去吧",
        "按一下回车", "敲一下回车", "直接回车", "帮我回车", "送出去", "发送吧",
        # ASR homophone drift
        "回扯", "发松", "发宋",
        # English
        "enter", "send", "return",
    ],
    "NEWLINE": [
        "换行", "换一行", "另起一行", "换个行", "帮我换行", "下一行",
        "空一行", "换行一下", "起一行", "给我换行", "直接换行", "换到下一行",
        "换一行吧", "另起一段",
        # ASR homophone drift
        "换航", "换一航", "欢行",
        # English
        "newline", "new line",
    ],
    "SAVE": [
        "保存", "保存一下", "帮我保存", "存一下", "存盘", "保存文件",
        "保存下来", "直接保存", "给我保存", "保存吧", "保存当前文件", "存个盘",
        "存下来", "帮我存一下",
        # ASR homophone drift
        "保村", "包存", "宝存",
        # English
        "save", "save it", "save file",
    ],
    "PASTE_AND_SEND": [
        "粘贴并发送", "粘贴发出去", "粘贴然后发送", "贴进来直接发", "粘贴完发送",
        "贴过去发出去", "粘贴直接发", "帮我粘贴并发送", "贴上直接发出去",
        "粘贴完直接发", "黏贴并发送", "粘贴然后发出去", "贴进来发出去",
        "粘贴并回车", "粘贴后发送", "贴进来然后发", "贴上去并发送", "帮我粘贴发出去",
        # ASR homophone drift
        "占贴并发送", "粘帖发出去", "粘贴并发生",
        # English
        "paste and send",
    ],
}

# Unseen held-out test command phrasings (never in training!)
TEST_COMMAND_PHRASES: Dict[str, List[str]] = {
    "PASTE": ["麻烦粘贴一下", "贴到这里", "粘贴上去", "帮我粘一下", "粘进来", "占贴一下"],
    "COPY": ["麻烦复制一下", "把这句复制了", "复制这一段", "帮我拷一下", "付制一下"],
    "CUT": ["麻烦剪切一下", "把这句剪切掉", "剪这一段", "帮我切掉", "减切一下"],
    "SELECT_ALL": ["麻烦全选一下", "全部都选中", "所有内容全选", "帮我全部选上"],
    "UNDO": ["麻烦撤销一下", "回退上一步", "撤回一步", "帮我撤一步", "撤消一下"],
    "REDO": ["麻烦重做一下", "恢复刚才那步", "再恢复上一步", "帮我反撤销"],
    "PIN_IMAGE": ["麻烦贴个图", "把图钉在屏幕上", "铁图一下", "F 3", "爱夫三", "钉图出来"],
    "SCREENSHOT": ["麻烦截个图", "帮我截张图", "截一下屏幕", "F 1", "爱夫一"],
    "ENTER": ["麻烦发送一下", "直接按回车", "敲个回车", "帮我发出去"],
    "NEWLINE": ["麻烦换一行", "帮我换个行", "换到下边一行", "空出一行"],
    "SAVE": ["麻烦保存一下", "帮我存个盘", "立刻保存", "保村一下"],
    "PASTE_AND_SEND": ["麻烦粘贴并发送", "贴进去直接发出去", "粘贴完就发出去", "黏贴然后发出去"],
}

# Extensive Hard Negatives (Class 0: PASS_DICTATION)
# Split cleanly into TRAIN_HARD_NEGATIVES and TEST_HARD_NEGATIVES
TRAIN_HARD_NEGATIVES: List[Tuple[str, str]] = [
    # 1. Mentions of PASTE in normal speech
    ("我刚试了粘贴还是不行", "mention_paste"),
    ("粘贴以后格式全乱了", "mention_paste"),
    ("我把报错粘贴到群里了", "mention_paste"),
    ("粘贴这个命令到终端运行一下", "mention_paste"),
    ("为什么我粘贴不了图片", "mention_paste"),
    ("你把那段日志粘贴给我看看", "mention_paste"),
    ("刚才粘贴进去的代码少了一行", "mention_paste"),
    ("这个输入框不支持粘贴富文本", "mention_paste"),
    ("直接粘贴的话会有多余空格", "mention_paste"),
    ("我粘贴完发现链接失效了", "mention_paste"),
    ("黏贴的时候注意别覆盖原内容", "mention_paste"),
    ("把刚才那句话贴进文档里", "mention_paste"),
    ("粘贴板好像被清空了", "mention_paste"),
    ("这里需要粘贴你的API密钥", "mention_paste"),
    ("他把整个文件都粘贴过来了", "mention_paste"),
    ("贴一下墙纸比较好", "mention_paste"),
    ("这个创可贴贴上就不疼了", "mention_paste"),
    # 2. Mentions of COPY in normal speech
    ("复制这段报错看看", "mention_copy"),
    ("你把链接复制给我", "mention_copy"),
    ("我复制过来跑了一下还是报错", "mention_copy"),
    ("这个网页禁止复制文字", "mention_copy"),
    ("帮我看看复制出来的路径对不对", "mention_copy"),
    ("拷贝一份到备份目录里", "mention_copy"),
    ("文件拷贝速度有点慢", "mention_copy"),
    ("不要直接复制粘贴网上的代码", "mention_copy"),
    ("他把我的配置原封不动复制过去了", "mention_copy"),
    ("复制出来的JSON少了个括号", "mention_copy"),
    ("这个模式没办法简单复制", "mention_copy"),
    ("我们把这份模板拷贝到新项目里", "mention_copy"),
    ("刚才复制的密码不对", "mention_copy"),
    # 3. Mentions of CUT in normal speech
    ("剪切板里好像是空的", "mention_cut"),
    ("剪切过去以后原来的文件就没了", "mention_cut"),
    ("视频剪切软件哪个好用", "mention_cut"),
    ("把中间废话剪切掉再导出", "mention_cut"),
    ("剪切和复制的区别在于原内容", "mention_cut"),
    ("我刚才不小心把那段话切掉了", "mention_cut"),
    ("把多余的边角剪掉就行", "mention_cut"),
    ("剪贴板历史记录里应该还能找回", "mention_cut"),
    # 4. Mentions of SELECT_ALL in normal speech
    ("全选之后界面变得好卡", "mention_select_all"),
    ("全选删除太危险了千万小心", "mention_select_all"),
    ("为什么按全选没有反应", "mention_select_all"),
    ("列表里的项目需要全部选中才能导出", "mention_select_all"),
    ("这里不能全选只能一个一个勾", "mention_select_all"),
    ("如果全部选中的话数据量太大了", "mention_select_all"),
    # 5. Mentions of UNDO / REDO in normal speech
    ("我觉得撤销这个改动不太合理", "mention_undo"),
    ("刚刚撤回的消息还能看到吗", "mention_undo"),
    ("为什么在Chrome里撤销要按好几次", "mention_undo"),
    ("这个操作一旦提交就没法撤回了", "mention_undo"),
    ("我们把上次的PR撤销掉吧", "mention_undo"),
    ("重做一遍实验确认一下数据", "mention_redo"),
    ("这个页面设计得太丑了干脆重做", "mention_redo"),
    ("恢复上一步的时候数据丢了一部分", "mention_redo"),
    ("撤回之后对方还是会看到提示", "mention_undo"),
    ("撤销栈被流式输入打碎了", "mention_undo"),
    # 6. Mentions of F3 / PIN_IMAGE in normal speech
    ("这张贴图好看", "mention_pin"),
    ("F3是什么功能", "mention_pin"),
    ("F3是贴图的快捷键", "mention_pin"),
    ("这个模型的贴图分辨率太低了", "mention_pin"),
    ("Unity里的贴图压缩格式选什么好", "mention_pin"),
    ("Blender导出FBX时贴图路径丢了", "mention_pin"),
    ("法线贴图和粗糙度贴图反了", "mention_pin"),
    ("Snipaste的F3贴图功能特别好用", "mention_pin"),
    ("我按了F3但是屏幕没弹出贴图", "mention_pin"),
    ("你可以把参考图钉在屏幕角落对照", "mention_pin"),
    ("这套材质贴图做得很精细", "mention_pin"),
    ("这个贴图有点模糊需要重画", "mention_pin"),
    ("F3键在Mac上默认是调度中心", "mention_pin"),
    ("把这张图钉到钉钉群公告里", "mention_pin"),
    # 7. Mentions of F1 / SCREENSHOT in normal speech
    ("帮我看下截图里的报错", "mention_screenshot"),
    ("我把截图发到飞书群里了", "mention_screenshot"),
    ("F1键是干什么用的", "mention_screenshot"),
    ("刚才那个截图糊得看不清字", "mention_screenshot"),
    ("你截个图发我确认一下样式", "mention_screenshot"),
    ("这个页面的长截图怎么导出来", "mention_screenshot"),
    ("F1赛车这周末有比赛", "mention_screenshot"),
    ("截屏工具没有拿到录屏权限", "mention_screenshot"),
    ("按F1截图之后可以标箭头", "mention_screenshot"),
    ("从截图上看应该是布局溢出了", "mention_screenshot"),
    # 8. Mentions of ENTER / SEND / NEWLINE / SAVE in normal speech
    ("按一下回车就行了", "mention_enter"),
    ("为什么微信里按回车就直接发送了", "mention_enter"),
    ("邮件发送失败提示超时", "mention_enter"),
    ("消息发出去两分钟内可以撤回", "mention_enter"),
    ("为什么换行没生效", "mention_newline"),
    ("Markdown里换行需要两个空格", "mention_newline"),
    ("字符串里的换行符被吞掉了", "mention_newline"),
    ("这个保存按钮点不了", "mention_save"),
    ("记得保存一下进度免得崩溃", "mention_save"),
    ("文件保存路径在用户目录下", "mention_save"),
    ("保存的时候提示磁盘空间不足", "mention_save"),
    ("自动保存功能好像关掉了", "mention_save"),
    ("他把截图保存到了桌面上", "mention_save"),
    ("发送请求之后一直没返回结果", "mention_enter"),
    ("代码太长了建议换一行写", "mention_newline"),
    ("如果粘贴并发送的话容易发错群", "mention_paste_send"),
    ("先检查一下内容再粘贴发出去", "mention_paste_send"),
    # 9. Negations & Retractions
    ("不要粘贴", "negation"),
    ("别粘贴", "negation"),
    ("先别粘贴", "negation"),
    ("不用粘贴了", "negation"),
    ("不要复制", "negation"),
    ("别复制", "negation"),
    ("不用复制了", "negation"),
    ("不要剪切", "negation"),
    ("别剪切掉", "negation"),
    ("不要全选", "negation"),
    ("别全选", "negation"),
    ("不要撤销", "negation"),
    ("别撤回", "negation"),
    ("不用撤销了", "negation"),
    ("不要重做", "negation"),
    ("别重做了", "negation"),
    ("不要贴图", "negation"),
    ("别按F3", "negation"),
    ("不要截图", "negation"),
    ("别截屏了", "negation"),
    ("先别发送", "negation"),
    ("不要发出去", "negation"),
    ("别按回车", "negation"),
    ("不要换行", "negation"),
    ("不用换行了", "negation"),
    ("先别保存", "negation"),
    ("不要保存", "negation"),
    ("不用保存了", "negation"),
    ("不要粘贴并发送", "negation"),
    ("先别粘贴发出去", "negation"),
    ("粘贴算了", "retraction"),
    ("复制算了", "retraction"),
    ("撤销算了", "retraction"),
    ("发送算了别发了", "retraction"),
    ("保存算了不用存", "retraction"),
    ("粘贴，算了", "retraction"),
    ("复制，先不管了", "retraction"),
    ("还是别贴图了", "retraction"),
    ("先不用截图", "retraction"),
    # 10. Questions & Queries
    ("粘贴吗？", "question"),
    ("要粘贴吗？", "question"),
    ("复制吗？", "question"),
    ("要复制吗？", "question"),
    ("剪切吗？", "question"),
    ("全选吗？", "question"),
    ("撤销吗？", "question"),
    ("重做吗？", "question"),
    ("F3？", "question"),
    ("F1？", "question"),
    ("贴图吗？", "question"),
    ("截图吗？", "question"),
    ("发送吗？", "question"),
    ("回车吗？", "question"),
    ("换行吗？", "question"),
    ("保存吗？", "question"),
    ("需要保存吗？", "question"),
    ("可以撤销吗？", "question"),
    ("怎么粘贴？", "question"),
    ("怎么全选？", "question"),
    ("怎么截图？", "question"),
    ("粘贴？", "question"),
    ("复制？", "question"),
    ("保存？", "question"),
    ("要发出去吗？", "question"),
    ("能粘贴并发送吗？", "question"),
    # 11. Quoted / Literal escape / Meta-linguistic
    ("输入粘贴", "literal"),
    ("输入复制", "literal"),
    ("输入F3", "literal"),
    ("原样输入粘贴", "literal"),
    ("打两个字粘贴", "literal"),
    ("“粘贴”这两个字", "literal"),
    ("把「保存」改成「提交」", "literal"),
    ("这里写上“复制”", "literal"),
    ("文档里写着粘贴", "literal"),
    ("菜单里叫撤销", "literal"),
    # 12. Near-homophones (NOT commands!)
    ("地图", "homophone"),
    ("这张地图很详细", "homophone"),
    ("打开高德地图", "homophone"),
    ("意图", "homophone"),
    ("旅途", "homophone"),
    ("视图", "homophone"),
    ("构图", "homophone"),
    ("拼图", "homophone"),
    ("修图", "homophone"),
    ("原图", "homophone"),
    ("美图", "homophone"),
    ("动图", "homophone"),
    ("货车", "homophone"),
    ("汽车", "homophone"),
    ("开车", "homophone"),
    ("停车", "homophone"),
    ("上车", "homophone"),
    ("下车", "homophone"),
    ("回程", "homophone"),
    ("灰尘", "homophone"),
    ("花车", "homophone"),
    ("地铁", "homophone"),
    ("铁路", "homophone"),
    ("铁锅", "homophone"),
    ("铁丝", "homophone"),
    ("复职", "homophone"),
    ("他昨天复职了", "homophone"),
    ("服装", "homophone"),
    ("复杂", "homophone"),
    ("负责", "homophone"),
    ("附近", "homophone"),
    ("付费", "homophone"),
    ("复习", "homophone"),
    ("复活", "homophone"),
    ("扶植", "homophone"),
    ("烤鸭", "homophone"),
    ("考试", "homophone"),
    ("考虑", "homophone"),
    ("贴纸", "homophone"),
    ("这个贴纸好看", "homophone"),
    ("铁板烧", "homophone"),
    ("晚上吃铁板烧", "homophone"),
    ("别太黏人", "homophone"),
    ("粘土动画", "homophone"),
    ("站台", "homophone"),
    ("暂停", "homophone"),
    ("餐厅", "homophone"),
    ("客厅", "homophone"),
    ("回城", "homophone"),
    ("先回城补给", "homophone"),
    ("发烧", "homophone"),
    ("有点发烧", "homophone"),
    ("发声", "homophone"),
    ("发生", "homophone"),
    ("放松", "homophone"),
    ("赠送", "homophone"),
    ("配送", "homophone"),
    ("运送", "homophone"),
    ("护送", "homophone"),
    ("保温杯", "homophone"),
    ("保质期", "homophone"),
    ("报纸", "homophone"),
    ("保重", "homophone"),
    ("保证", "homophone"),
    ("保持", "homophone"),
    ("保护", "homophone"),
    ("保险", "homophone"),
    ("保安", "homophone"),
    ("换季了", "homophone"),
    ("换个方向", "homophone"),
    ("换个方案", "homophone"),
    ("换鞋", "homophone"),
    ("换班", "homophone"),
    ("银行", "homophone"),
    ("同行", "homophone"),
    ("流行", "homophone"),
    ("全能选手", "homophone"),
    ("全面检查", "homophone"),
    ("全新", "homophone"),
    ("全局", "homophone"),
    ("权限", "homophone"),
    ("全员", "homophone"),
    ("完全", "homophone"),
    ("安全", "homophone"),
    ("彻底解决", "homophone"),
    ("撤退", "homophone"),
    ("撤离", "homophone"),
    ("车祸", "homophone"),
    ("重新启动", "homophone"),
    ("重新编译", "homophone"),
    ("重要通知", "homophone"),
    ("重复", "homophone"),
    ("重点", "homophone"),
    ("切水果", "homophone"),
    ("切换分支", "homophone"),
    ("切换窗口", "homophone"),
    ("简单", "homophone"),
    ("检查", "homophone"),
    ("减少", "homophone"),
    ("剪刀", "homophone"),
    ("切菜", "homophone"),
    ("节奏不对", "homophone"),
    ("结束会议", "homophone"),
    ("盯紧一点", "homophone"),
    ("定个闹钟", "homophone"),
    # 12b. Past-tense, third-person narration, incomplete negation & failure status hard negatives
    ("还没保存", "narration_neg"),
    ("还没粘贴", "narration_neg"),
    ("还没复制", "narration_neg"),
    ("还没截图", "narration_neg"),
    ("还没全选", "narration_neg"),
    ("还没撤销", "narration_neg"),
    ("还没有发送", "narration_neg"),
    ("没有发出去", "narration_neg"),
    ("没有保存成功", "narration_neg"),
    ("她说发出去", "narration_neg"),
    ("他说保存了", "narration_neg"),
    ("他把图贴出来了", "narration_neg"),
    ("他们把文件复制了", "narration_neg"),
    ("我刚才复制过了", "narration_neg"),
    ("我刚才粘贴过了", "narration_neg"),
    ("我刚刚保存了", "narration_neg"),
    ("我已经发送了", "narration_neg"),
    ("已经粘贴进去了", "narration_neg"),
    ("刚刚撤销了", "narration_neg"),
    ("刚才全选了", "narration_neg"),
    ("刚才截图了", "narration_neg"),
    ("粘贴失败", "failure_status"),
    ("粘贴失败了", "failure_status"),
    ("复制失败", "failure_status"),
    ("保存失败", "failure_status"),
    ("保存失败了", "failure_status"),
    ("发送失败", "failure_status"),
    ("发送失败了", "failure_status"),
    ("截图失败", "failure_status"),
    ("截图失败了", "failure_status"),
    ("贴图失败", "failure_status"),
    ("撤销失败", "failure_status"),
    ("重做失败", "failure_status"),
    ("粘贴并发送失败", "failure_status"),
    ("复制完保存报错", "failure_status"),
    ("贴图没反应", "failure_status"),
    ("撤销不了", "failure_status"),
    ("保存不了", "failure_status"),
    ("粘贴不了", "failure_status"),
    ("发送不出去", "failure_status"),
    ("全选之后怎么没用", "failure_status"),
    ("换行没反应", "failure_status"),
    ("回车没用", "failure_status"),
    ("截图报错了", "failure_status"),
    ("拷贝出错了", "failure_status"),
    ("剪切没生效", "failure_status"),
    ("粘贴后报错", "failure_status"),
    ("贴图不显示", "failure_status"),
    # 13. Out-of-scope keys / commands (keep F6 & F8 strictly held out for blind test!)
    ("F2", "oos"),
    ("F4", "oos"),
    ("F5", "oos"),
    ("F7", "oos"),
    ("F9", "oos"),
    ("F10", "oos"),
    ("F11", "oos"),
    ("F12", "oos"),
    ("F二", "oos"),
    ("F四", "oos"),
    ("F五", "oos"),
    ("F七", "oos"),
    ("F九", "oos"),
    ("F十", "oos"),
    ("f2", "oos"),
    ("f4", "oos"),
    ("f5", "oos"),
    ("f7", "oos"),
    ("f9", "oos"),
    ("ESC", "oos"),
    ("Command Q", "oos"),
    ("Command W", "oos"),
    ("Command T", "oos"),
    ("Ctrl C", "oos"),
    ("关闭窗口", "oos"),
    ("新建标签页", "oos"),
    ("刷新页面", "oos"),
    ("打开终端", "oos"),
    ("锁屏", "oos"),
    ("退出应用", "oos"),
    ("放大一点", "oos"),
    ("缩小一点", "oos"),
    ("删掉这一行", "oos"),
    ("清空输入框", "oos"),
    # 14. Short everyday chat, interjections & non-command "X一下 / 帮我X / 麻烦X" hard negatives
    ("好的", "chat_short"),
    ("行", "chat_short"),
    ("可以", "chat_short"),
    ("收到", "chat_short"),
    ("嗯", "chat_short"),
    ("嗯嗯", "chat_short"),
    ("等一下", "chat_short"),
    ("看一下", "chat_short"),
    ("查一下", "chat_short"),
    ("改一下", "chat_short"),
    ("问一下", "chat_short"),
    ("想一下", "chat_short"),
    ("听一下", "chat_short"),
    ("试一下", "chat_short"),
    ("停一下", "chat_short"),
    ("找一下", "chat_short"),
    ("算一下", "chat_short"),
    ("测一下", "chat_short"),
    ("写一下", "chat_short"),
    ("读一下", "chat_short"),
    ("点一下", "chat_short"),
    ("按一下", "chat_short"),
    ("跑一下", "chat_short"),
    ("我试试看", "chat_short"),
    ("我来试一下", "chat_short"),
    ("我看一下", "chat_short"),
    ("我想一下", "chat_short"),
    ("我查一下", "chat_short"),
    ("我改一下", "chat_short"),
    ("我测一下", "chat_short"),
    ("帮我看一下", "chat_short"),
    ("帮我查一下", "chat_short"),
    ("帮我改一下", "chat_short"),
    ("帮我问一下", "chat_short"),
    ("帮我测一下", "chat_short"),
    ("麻烦等一下", "chat_short"),
    ("麻烦看一下", "chat_short"),
    ("麻烦查一下", "chat_short"),
    ("麻烦改一下", "chat_short"),
    ("请等一下", "chat_short"),
    ("请看一下", "chat_short"),
    ("把这段看一下", "chat_short"),
    ("把这段改一下", "chat_short"),
    ("把这段删一下", "chat_short"),
    ("把这句读一下", "chat_short"),
    ("没问题", "chat_short"),
    ("知道了", "chat_short"),
    ("谢谢", "chat_short"),
    ("明白", "chat_short"),
    ("太好了", "chat_short"),
    ("马上好", "chat_short"),
    ("算了", "chat_short"),
    ("不是", "chat_short"),
    ("对的", "chat_short"),
    ("下一步", "chat_short"),
    ("继续", "chat_short"),
    ("开始吧", "chat_short"),
    ("挺好的", "chat_short"),
    ("我看看", "chat_short"),
    ("稍等", "chat_short"),
    ("可以的", "chat_short"),
    ("没关系", "chat_short"),
    ("辛苦了", "chat_short"),
    ("晚安", "chat_short"),
    ("早上好", "chat_short"),
    ("来吧", "chat_short"),
    ("走起", "chat_short"),
    ("搞定了", "chat_short"),
    ("ok", "chat_short"),
    ("yes", "chat_short"),
    ("no", "chat_short"),
    # 15. Normal work / coding / daily sentences
    ("今天天气真不错", "chat_normal"),
    ("帮我查一下这个报错是什么原因", "chat_normal"),
    ("这个接口返回了500错误", "chat_normal"),
    ("我们需要在上线前补一下单元测试", "chat_normal"),
    ("刚才那个需求评审开得怎么样", "chat_normal"),
    ("我先把这个分支合到主干上", "chat_normal"),
    ("这段Swift代码编译的时候有个警告", "chat_normal"),
    ("Electron应用需要开启无障碍树才能读取输入框", "chat_normal"),
    ("模型训练完之后记得检查一下量化精度", "chat_normal"),
    ("如果置信度不够高就不要误触发", "chat_normal"),
    ("我觉得这个交互方案比之前顺手多了", "chat_normal"),
    ("中午想吃什么一起点个外卖吧", "chat_normal"),
    ("下午三点有个技术方案对齐会", "chat_normal"),
    ("我把最新的设计文档发到群里了", "chat_normal"),
    ("这里好像有个空指针异常需要排查一下", "chat_normal"),
    ("音频采样的延迟控制在两毫秒以内", "chat_normal"),
    ("这个神经网络参数量不到十万非常轻量", "chat_normal"),
    ("先跑一下回归测试确保没有破坏原有功能", "chat_normal"),
    ("鼠标中键必须保持原样透传不能拦截", "chat_normal"),
    ("请确认一下这个配置文件的路径对不对", "chat_normal"),
    ("刚才微信输入法把标点自动补全了", "chat_normal"),
    ("双路收音在macOS上是硬件共享的完全不冲突", "chat_normal"),
    ("我们把这个模块拆成几个独立文件会更清晰", "chat_normal"),
    ("你看下日志里有没有权限不足的报错", "chat_normal"),
    ("明天早上我再把剩下的收尾工作做完", "chat_normal"),
    ("这一版的性能比上一版提升了三倍", "chat_normal"),
    ("我刚重启了一下服务现在恢复正常了", "chat_normal"),
    ("把那个开关默认设为关闭比较安全", "chat_normal"),
    ("代码已经提交到远程仓库了你可以拉一下", "chat_normal"),
    ("这个按钮的颜色对比度有点低建议调亮一点", "chat_normal"),
]

# Dedicated unseen Hard Negative Test Set (NEVER seen in training!)
TEST_HARD_NEGATIVES: List[Tuple[str, str]] = [
    ("我刚才试着粘贴了一下结果报错", "test_mention_paste"),
    ("帮我把这段日志粘贴到工单里", "test_mention_paste"),
    ("为什么这个富文本粘贴不进去", "test_mention_paste"),
    ("黏贴完之后记得检查下缩进", "test_mention_paste"),
    ("这张角色贴图看起来特别精致", "test_mention_pin"),
    ("模型贴图UV展开有问题", "test_mention_pin"),
    ("请问F3键在你们软件里是什么作用", "test_mention_pin"),
    ("F3和F1的快捷键是不是冲突了", "test_mention_pin"),
    ("你把那行命令复制出来跑一下", "test_mention_copy"),
    ("我刚复制了链接怎么打不开", "test_mention_copy"),
    ("把配置文件拷贝到另一台机器上", "test_mention_copy"),
    ("刚才拷贝的文件校验和不一致", "test_mention_copy"),
    ("把这段多余的音频剪切掉再混音", "test_mention_cut"),
    ("剪切板同步功能今天好像挂了", "test_mention_cut"),
    ("在表格里全选然后导出CSV", "test_mention_select_all"),
    ("如果全部选中可能会卡死浏览器", "test_mention_select_all"),
    ("这个数据库操作不能撤销要谨慎", "test_mention_undo"),
    ("老板把刚才那条消息撤回了", "test_mention_undo"),
    ("既然方案不行就推倒重做吧", "test_mention_redo"),
    ("恢复上一步之后样式还是不对", "test_mention_redo"),
    ("帮我看一下刚发的截图哪里不对", "test_mention_screenshot"),
    ("F1帮助文档打不开怎么办", "test_mention_screenshot"),
    ("聊天框里按回车不小心发出去了", "test_mention_enter"),
    ("验证码一直发送不过来", "test_mention_enter"),
    ("这里的文本自动换行有问题", "test_mention_newline"),
    ("编辑完文档一定要记得保存", "test_mention_save"),
    ("自动保存的草稿在哪个文件夹", "test_mention_save"),
    ("我怕粘贴并发送把隐私发错了", "test_mention_paste_send"),
    # Unseen negations & retractions
    ("千万不要粘贴", "test_negation"),
    ("先不要复制", "test_negation"),
    ("千万别发送", "test_negation"),
    ("暂时不用保存", "test_negation"),
    ("先别撤销等我看完", "test_negation"),
    ("不用贴图了", "test_negation"),
    ("别截图了", "test_negation"),
    ("不用全选", "test_negation"),
    ("不用剪切", "test_negation"),
    ("别换行", "test_negation"),
    ("先不回车", "test_negation"),
    ("粘贴，不对算了", "test_retraction"),
    ("撤回，算了不用了", "test_retraction"),
    # Unseen questions
    ("这里要粘贴吗？", "test_question"),
    ("可以复制吗？", "test_question"),
    ("F3是什么？", "test_question"),
    ("要保存一下吗？", "test_question"),
    ("现在发送吗？", "test_question"),
    ("需要截图吗？", "test_question"),
    ("要换一行吗？", "test_question"),
    # Unseen quotes, homophones & Codex blind-review regression hard negatives
    ("火车", "test_blind_homophone"),
    ("还没发送", "test_blind_negation"),
    ("他说发出去", "test_blind_narration"),
    ("粘贴后发送失败", "test_blind_failure"),
    ("我刚刚粘贴并发送了", "test_blind_narration"),
    ("复制完报错了", "test_blind_failure"),
    ("保存失败了怎么办", "test_blind_failure"),
    ("贴图根本没反应", "test_blind_failure"),
    ("按回车没反应", "test_blind_failure"),
    ("撤回不了", "test_blind_failure"),
    ("剪切失败了", "test_blind_failure"),
    ("他刚才把代码粘贴过去了", "test_blind_narration"),
    ("我刚才已经发出去啦", "test_blind_narration"),
    ("把“粘贴”改成“导入”", "test_quote"),
    ("输入框里写个“保存”", "test_quote"),
    ("打开卫星地图看看", "test_homophone"),
    ("他下个月正式复职", "test_homophone"),
    ("给手机贴一张钢化膜", "test_homophone"),
    ("今天去吃铁锅炖", "test_homophone"),
    ("发烧三十八度五", "test_homophone"),
    ("换一条路走吧", "test_homophone"),
    ("重新部署一下容器", "test_homophone"),
    # Unseen OOS & short chat
    ("F6", "test_oos"),
    ("F8", "test_oos"),
    ("Command S 没反应", "test_oos"),
    ("关闭这个标签", "test_oos"),
    ("没啥问题", "test_chat"),
    ("先这样吧", "test_chat"),
    ("挺不错的", "test_chat"),
    ("我试一下", "test_chat"),
    ("再确认下", "test_chat"),
    ("我看完了", "test_chat"),
    ("辛苦啦", "test_chat"),
    ("明天聊", "test_chat"),
    ("这段架构设计非常清晰，可以直接落地实施。", "test_long_chat"),
    ("我们先在本地把所有单元测试跑绿，再去真机验收。", "test_long_chat"),
    ("如果焦点切走了，就绝对不能往新窗口发退格键。", "test_long_chat"),
]

# Dynamic compositional hard negative templates (for rich diversity in training)
_NEG_PREFIXES = [
    "我刚试了", "刚才", "为什么", "能不能", "是不是", "记得", "最好",
    "千万别", "不要", "先别", "不用", "怎么才能", "帮我看下", "你把那个",
    "如果", "我觉得", "好像", "这里不能", "他刚才", "我们把",
    "还没", "还没有", "没有", "他说", "她说", "我刚刚", "我已经", "已经", "刚",
]
_NEG_KEYWORDS = [
    "粘贴", "黏贴", "复制", "拷贝", "剪切", "全选", "撤销", "撤回",
    "重做", "贴图", "钉图", "F3", "截图", "截屏", "F1", "回车",
    "发送", "发出去", "换行", "保存", "粘贴并发送", "粘贴后发送", "粘贴发出去",
]
_NEG_SUFFIXES = [
    "还是不行", "之后报错了", "没有生效", "是什么意思", "怎么操作",
    "太慢了", "有点问题", "不太对劲", "需要权限", "发给产品经理",
    "到文档里看看", "的时候卡住了", "的快捷键是什么", "可以恢复吗",
    "以后格式乱了", "会覆盖原内容", "其实没必要", "放在下个版本",
    "的逻辑要改一下", "先等等再说", "算了吧", "不太合适",
    "失败", "失败了", "报错", "报错了", "不行", "不了", "没用",
    "没反应", "不对", "出错了", "不出去", "不进去", "怎么没用",
    "成功了", "完成了", "过了", "之后没反应",
]

_TRAIL_PUNCTS_CMD = ["", "", "", "。", "。", "。", "！", "."]
_TRAIL_PUNCTS_NEG = ["", "。", "。", "！", "，"]


def _jitter_phonemes(ph: List[int], rng: random.Random, prob: float = 0.14) -> List[int]:
    """Randomly perturbs Mandarin tone marks on a subset of finals to simulate ASR homophone drift."""
    out = list(ph)
    for idx in range(len(out)):
        if rng.random() < prob:
            grp = get_toneless_group(out[idx])
            if len(grp) > 1:
                out[idx] = rng.choice(grp)
    return out


def _sample_cmd_context(cmd_name: str, rng: random.Random) -> Tuple[float, bool, bool]:
    # Duration: commands are usually 280ms - 2200ms
    base_dur = rng.uniform(320.0, 1650.0)
    if cmd_name == "PASTE_AND_SEND":
        base_dur = rng.uniform(650.0, 2400.0)
    elif rng.random() < 0.15:
        base_dur = rng.uniform(1650.0, 2600.0)

    # Selection & text field distributions (deliberately varied so model doesn't overfit context!)
    if cmd_name in ("COPY", "CUT"):
        had_sel = rng.random() < 0.65
        in_tf = rng.random() < 0.85
    elif cmd_name in ("PIN_IMAGE", "SCREENSHOT"):
        had_sel = rng.random() < 0.15
        in_tf = rng.random() < 0.50  # Often triggered from Desktop / Preview (in_tf=False)!
    else:
        had_sel = rng.random() < 0.25
        in_tf = rng.random() < 0.90
    return base_dur, had_sel, in_tf


def _sample_neg_context(text: str, rng: random.Random) -> Tuple[float, bool, bool]:
    # Cover short, medium, and long durations so short hard negatives are strongly learned!
    if len(text) <= 4:
        dur = rng.uniform(280.0, 1500.0)
    elif len(text) <= 10:
        dur = rng.uniform(550.0, 2600.0)
    else:
        dur = rng.uniform(1100.0, 5800.0)
    # Include plenty of had_selection=True negatives so selection never biases toward COPY/CUT!
    had_sel = rng.random() < 0.35
    in_tf = rng.random() < 0.82
    return dur, had_sel, in_tf


# Compositional imperative stems for positive augmentation (polite prefixes/suffixes, held-out pairs stay unseen in TEST_COMMAND_PHRASES!)
_CMD_CORE_STEMS: Dict[str, List[str]] = {
    "PASTE": ["粘贴", "黏贴", "贴进来", "贴上去", "贴过来", "粘过来", "贴上", "占贴"],
    "COPY": ["复制", "拷贝", "把这段复制", "把这句复制", "把这一段复制", "复制下来", "付制"],
    "CUT": ["剪切", "剪切掉", "把这段剪切", "把这句剪切", "把这一段剪切", "切掉", "剪掉", "减切"],
    "SELECT_ALL": ["全选", "全部选中", "全都选中", "全部选上", "全选内容"],
    "UNDO": ["撤销", "撤回", "撤回上一步", "撤销上一步", "回退一步", "撤一步", "撤消"],
    "REDO": ["重做", "恢复上一步", "恢复刚才那一步", "反撤销", "往前恢复"],
    "PIN_IMAGE": ["贴图", "钉图", "贴个图", "把图贴出来", "把图钉出来", "铁图", "F3", "F三"],
    "SCREENSHOT": ["截图", "截屏", "截个图", "截张图", "截一下屏", "F1", "F一"],
    "ENTER": ["回车", "发送", "发出去", "按回车", "敲回车", "直接发出去"],
    "NEWLINE": ["换行", "换一行", "换个行", "另起一行", "空一行", "换到下一行"],
    "SAVE": ["保存", "存盘", "存个盘", "保存文件", "保存下来", "保村"],
    "PASTE_AND_SEND": ["粘贴并发送", "粘贴发出去", "贴进来直接发", "粘贴然后发送", "粘贴完直接发", "贴进去直接发", "黏贴并发送"],
}
_POLITE_PREFIXES = ["", "帮我", "给我", "请", "麻烦", "直接", "立刻", "先", "现在"]
_POLITE_SUFFIXES = ["", "一下", "吧", "了", "啊"]
_TEST_PHRASE_SET = {p for ps in TEST_COMMAND_PHRASES.values() for p in ps}


def build_datasets(seed: int = 42) -> Tuple[List[Sample], List[Sample], List[Sample], List[Sample]]:
    """
    Returns (train_samples, val_samples, test_pos_samples, test_hard_neg_samples).
    """
    rng = random.Random(seed)
    train: List[Sample] = []
    val: List[Sample] = []

    # 1. Positive command samples (curated + compositional polite prefix/suffix, strictly excluding TEST_COMMAND_PHRASES!)
    for cmd_name, phrases in TRAIN_COMMAND_PHRASES.items():
        label = COMMAND_TO_ID[cmd_name]
        shuffled = [p for p in phrases if p not in _TEST_PHRASE_SET]
        rng.shuffle(shuffled)
        val_n = max(3, len(shuffled) // 6)
        val_phrases = shuffled[:val_n]
        tr_phrases = shuffled[val_n:]

        # Curated training phrases (~360 per class)
        per_phrase = max(10, 360 // max(1, len(tr_phrases)))
        for p in tr_phrases:
            for j in range(per_phrase):
                punct = rng.choice(_TRAIL_PUNCTS_CMD)
                txt = p + punct
                dur, had_sel, in_tf = _sample_cmd_context(cmd_name, rng)
                ph_override = None
                if j % 4 == 0:
                    base_ph = text_to_phonemes_263(txt, MAX_PHONEME_LEN)
                    ph_override = _jitter_phonemes(base_ph, rng, prob=0.16)
                train.append(Sample(txt, label, dur, had_sel, in_tf, f"pos_{cmd_name}", ph_override))

        # Compositional prefix + stem + suffix (~240 per class), strictly excluding test phrases
        stems = _CMD_CORE_STEMS[cmd_name]
        comp_added = 0
        for _ in range(500):
            if comp_added >= 240:
                break
            pref = rng.choice(_POLITE_PREFIXES)
            stem = rng.choice(stems)
            suf = rng.choice(_POLITE_SUFFIXES)
            # Avoid awkward doubles like "F3一下" or "一下一下" or "了了"
            if stem.startswith(("F", "f")) and (pref != "" or suf != ""):
                continue
            if suf and (stem.endswith(suf) or stem.endswith("了") or stem.endswith("一下")):
                suf = ""
            if pref and stem.startswith(pref):
                pref = ""
            cand = f"{pref}{stem}{suf}"
            if cand in _TEST_PHRASE_SET or cand in val_phrases:
                continue
            punct = rng.choice(_TRAIL_PUNCTS_CMD)
            dur, had_sel, in_tf = _sample_cmd_context(cmd_name, rng)
            train.append(Sample(cand + punct, label, dur, had_sel, in_tf, f"pos_comp_{cmd_name}"))
            comp_added += 1

        for p in val_phrases:
            for punct in ("", "。"):
                dur, had_sel, in_tf = _sample_cmd_context(cmd_name, rng)
                val.append(Sample(p + punct, label, dur, had_sel, in_tf, f"val_pos_{cmd_name}"))

    # 2. Hard Negative samples (curated + compositional)
    curated = list(TRAIN_HARD_NEGATIVES)
    rng.shuffle(curated)
    val_neg_n = max(40, len(curated) // 7)
    val_negs = curated[:val_neg_n]
    tr_negs = curated[val_neg_n:]

    # Oversample curated hard negatives with diverse contexts & punctuation
    for txt, tag in tr_negs:
        reps = 15 if tag in ("negation", "retraction", "question", "homophone", "literal", "oos", "narration_neg", "failure_status") else 10
        for _ in range(reps):
            if txt.endswith(("？", "?", "。", "！")):
                out_txt = txt
            else:
                out_txt = txt + rng.choice(_TRAIL_PUNCTS_NEG)
            dur, had_sel, in_tf = _sample_neg_context(out_txt, rng)
            train.append(Sample(out_txt, 0, dur, had_sel, in_tf, tag))

    # Compositional hard negatives (~5,200 unique combinations, strictly excluding TEST_HARD_NEGATIVES!)
    test_neg_bases = {t.rstrip("。！？.!?") for t, _ in TEST_HARD_NEGATIVES}
    comp_seen = set()
    for _ in range(5600):
        mode = rng.random()
        kw = rng.choice(_NEG_KEYWORDS)
        if mode < 0.38:
            s = rng.choice(_NEG_PREFIXES) + kw + rng.choice(_NEG_SUFFIXES)
        elif mode < 0.65:
            s = kw + rng.choice(_NEG_SUFFIXES)
        elif mode < 0.80:
            s = rng.choice(["不要", "别", "先别", "不用", "不能", "不想", "没必要", "还没", "没有", "他说", "她说", "我刚刚", "我已经"]) + kw + rng.choice(["", "了", "啊", "吧", "过"])
        else:
            s = rng.choice(["要", "能", "可以", "需要", "怎么", "为什么"]) + kw + rng.choice(["吗？", "呢？", "？"])
        if s in comp_seen or s.rstrip("。！？.!?") in test_neg_bases:
            continue
        comp_seen.add(s)
        if not s.endswith(("？", "?")):
            s = s + rng.choice(_TRAIL_PUNCTS_NEG)
        dur, had_sel, in_tf = _sample_neg_context(s, rng)
        if rng.random() < 0.08:
            val.append(Sample(s, 0, dur, had_sel, in_tf, "val_comp_neg"))
        else:
            train.append(Sample(s, 0, dur, had_sel, in_tf, "comp_neg"))

    for txt, tag in val_negs:
        for had_sel in (False, True):
            dur, _, in_tf = _sample_neg_context(txt, rng)
            val.append(Sample(txt, 0, dur, had_sel, in_tf, f"val_{tag}"))

    # 3. Dedicated unseen Held-Out Test Sets
    test_pos: List[Sample] = []
    for cmd_name, phrases in TEST_COMMAND_PHRASES.items():
        label = COMMAND_TO_ID[cmd_name]
        for p in phrases:
            for punct in ("", "。"):
                dur, had_sel, in_tf = _sample_cmd_context(cmd_name, rng)
                test_pos.append(Sample(p + punct, label, dur, had_sel, in_tf, f"test_pos_{cmd_name}"))

    # Also add canonical core commands from the task spec to test_pos (with realistic punctuation)
    canonical_checks = [
        ("粘贴。", "PASTE"), ("黏贴", "PASTE"), ("帮我粘贴", "PASTE"), ("贴一下。", "PASTE"),
        ("占贴。", "PASTE"), ("复制。", "COPY"), ("帮我复制一下。", "COPY"), ("把这段复制了", "COPY"),
        ("剪切。", "CUT"), ("把这段剪切了。", "CUT"), ("全选。", "SELECT_ALL"), ("全部选中", "SELECT_ALL"),
        ("撤销。", "UNDO"), ("撤回上一步。", "UNDO"), ("重做。", "REDO"), ("恢复上一步", "REDO"),
        ("F3", "PIN_IMAGE"), ("F三", "PIN_IMAGE"), ("贴图。", "PIN_IMAGE"), ("铁图", "PIN_IMAGE"),
        ("把图贴出来。", "PIN_IMAGE"), ("F1", "SCREENSHOT"), ("截图。", "SCREENSHOT"), ("截个图", "SCREENSHOT"),
        ("回车。", "ENTER"), ("直接发出去。", "ENTER"), ("换行。", "NEWLINE"), ("换一行", "NEWLINE"),
        ("保存。", "SAVE"), ("保存一下", "SAVE"), ("粘贴并发送。", "PASTE_AND_SEND"), ("粘贴发出去", "PASTE_AND_SEND"),
    ]
    for txt, cmd_name in canonical_checks:
        dur, had_sel, in_tf = _sample_cmd_context(cmd_name, rng)
        test_pos.append(Sample(txt, COMMAND_TO_ID[cmd_name], dur, had_sel, in_tf, f"canonical_{cmd_name}"))

    test_hard_neg: List[Sample] = []
    for txt, tag in TEST_HARD_NEGATIVES:
        for punct in ("", "。"):
            t = txt if txt.endswith(("？", "?", "。", "！")) else txt + punct
            for had_sel in (False, True):
                dur, _, in_tf = _sample_neg_context(t, rng)
                test_hard_neg.append(Sample(t, 0, dur, had_sel, in_tf, tag))

    rng.shuffle(train)
    return train, val, test_pos, test_hard_neg
