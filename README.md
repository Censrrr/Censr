# Censr · Private screenshot sharing on macOS

**ForgeHacks · AI + Cybersecurity** · Version 0.7.2 (build 10) · macOS 14+ · SwiftUI

Capture a region with ⌘⇧2, review suggested masks, and copy a flattened PNG with ⌘C. Drop, paste or open an image to try the same workflow without screen recording permission. The UI supports English and Simplified Chinese.

### Build and test

Install the Apple command line developer tools. From the repository root run:

```sh
./build.sh ./Censr.app
open ./Censr.app
./test.sh
```

The app is ad hoc signed for local testing. The first capture requests Screen Recording access. No account or model download is needed for normal editing. Choose File → Open AI Example to try a synthetic screenshot with nine preset regions. The home address has no preset region. For independent detection, open Examples/Example.png or use your own test data.

### How it works

* Apple Vision reads text and locates faces and QR codes. If text recognition fails, a locally installed Tesseract can read Chinese and English using the data in [tessdata](tessdata/README.md). Censr pipes image data to Tesseract. Region capture uses a private temporary directory and attempts to remove it after reading the PNG. An unexpected exit can leave a file behind. Face and QR detection can be unavailable independently.
* Rules identify likely credentials, contact information, URLs, addresses and long numbers. A layout detector suggests chat names and avatars. Scores control default selections and are not calibrated probabilities.
* Optional scene analysis uses local Ollama with Qwen3.5 4B. Install it with `ollama pull qwen3.5:4b` and choose Scene analysis → Analyze preview. The local service receives the masked preview and region metadata. Any unmasked pixels are visible to that service. No external inference endpoint is configured.
* The model classifies visible regions and can propose additional ones. Sharing intent affects how internal details are handled. You can keep, hide, adjust, or undo suggestions. Check Output runs the local detector on the masked result.

### 0.7.2

Undoing a mask restores the warning for an exposed AI-identified credential. A full manual mask clears the warning. If a detector is unavailable during a rescan, its previous regions stay in place. Copy and Save also warn if AI review is still running. The [change log](CHANGELOG.md) includes the English detection fixes in 0.7.1.

### 0.7

Added detection of authorization headers, service keys, database credentials, multiline private keys, wrapped codes, address columns and tracking IDs. Unmasked AI credential findings now trigger the existing export warning. The fallback OCR uses local contrast, grid removal and a second pass for difficult images. No extra controls were added.

Review the entire screenshot, especially low-resolution forms, watermarks, and wrapped text. Detection can miss or partially cover a value. A clean rescan is not evidence that sharing is safe. Source files and earlier clipboard contents may remain on the device. The public repository includes synthetic examples only.

### Releases

Use a release branch and a version tag per tested build. Keep private test inputs, OCR text, generated applications and local configuration out of Git. See [CHANGELOG.md](CHANGELOG.md).

## 中文说明

Censr 是一款 macOS 截图隐私助手。使用 ⌘⇧2 框选屏幕，确认遮挡后按 ⌘C 复制。也可拖入或粘贴单张静态图片。

### 0.7.2 · 导出提醒

撤销遮挡后，如果 AI 识别的凭据再次可见，应用会恢复提醒。重新扫描时，未能完成的检测会保留原有区域。AI 分析尚未完成时，复制或保存前会有提示。具体变化见[版本记录](CHANGELOG.md)。

### 0.7 · 凭据与中文表格

可识别更多授权字段、跨行私钥、住址列和交易编号。AI 标为登录凭据的可见区域会触发导出提醒。基础识别无需 Ollama。如果 Apple Vision 文字识别失败，本机已安装的 Tesseract 可使用随附的中英文数据。低清图片、斜向水印和换行文字仍可能漏检。

## 0.6 · 全图检查 / Find missed details

用「场景分析 → 分析预览图」检查整张预览图。原先未框出的住址、姓名、私人群组、联系方式和凭据也可能被发现。点击紫色虚线框即可遮挡，或沿用「遮挡 N 处」。默认等待用户选择，类别偏好优先。即使没有已有候选，也可以分析。无需额外模型。

在「文件 → 打开 AI 示例」中观察 Home address。这个字段没有预设框。其他 9 个区域使用示例标注。模型在一次请求中判断已有区域，并提出最多 6 个新区域。程序将位置映射到原图，参考文字边缘扩大范围，过滤重复或无效的框。请检查文字两端和其他未标记区域，模型仍可能漏检、误判或只框住一部分。⌘Z 可撤销添加。

**Analyze preview** now searches the masked preview for missed information, even with no existing candidates. Try the home address in **File → Open AI Example**. It has no preset box. Click a new violet outline to hide it or use the usual group action. Double-check boundaries and unmarked content before sharing.

## 0.5.1 · 查看 AI 判断 / Review AI decisions

启动时展示含昵称与内部工单的虚构样图。选择「文件 → 打开 AI 示例」可再次查看，原版样图仍在「文件 → 打开示例」。两个示例均预设候选框，点击「场景分析 → 分析预览图」才会调用本机模型。采用默认设置时，新图 9 处候选中有 5 处已遮挡，剩余 4 处交由 AI 判断。分享策略、个人偏好与模型版本都会影响结果。

点击「AI 已看」查看分析时的逐项建议，点击列表中的条目可定位。技术用途、公开信息、身份等标签来自模型，遮挡建议由分享策略决定。已确认、已遮挡及设置了固定偏好的区域不会交给模型逐项判断。

Choose **File → Open AI Example**, then **Scene analysis → Analyze preview**. Click **AI reviewed** for the full decision list. Select a row to locate it in the image. Try Public and Tech support before applying masks. The sample regions are preset, while every analysis uses your local model. The classic sample is under **File → Open Example**.

## 0.5 · 本机场景分析 / Local scene analysis

在 Mac 上打开 Ollama。若缺少模型，在终端执行 `ollama pull qwen3.5:4b`。模型保存在 Ollama 目录里，安装包不含模型。默认 4B，也可选已在本机安装的 qwen3-vl:4b、qwen3.5:2b、qwen3.5:9b。普通截图、标注与导出不依赖 Ollama。

1. 导入图片，等待本机检测完成。检查栏内点「场景分析」，选择公开分享或技术支持。点「分析预览图」才会使用视觉模型。
2. 模型只收到已遮挡的缩略图（长边上限 1280 像素）、候选框编号、类别及归一化位置。缩略图中的未选区域仍然可见。请使用可信的本机 Ollama。应用仅向 127.0.0.1:11434 发请求，不跟随重定向，不调用云模型。需要时可在 Ollama 禁用云功能。
3. 模型逐项给出用途，由应用根据分享目的生成建议。内部工单在公开分享时建议遮挡，用于技术支持时默认保留。模型建议以星光图标标出，可逐个选择，或点「遮挡 N 处」一起采用，⌘Z 撤销。逐项分类仅考虑前 80 个仍可见、无手动决定且使用分数策略的候选。不会自动取消遮挡、触发导出或访问截图内的网址。无新建议也可能有遗漏。
4. 分析期间可停止或编辑，编辑会取消当次请求。新图或重新识别会清除旧建议。模型未安装、超时或输出错误时保留当前选择。复查成品仍使用原本的中高风险检测，不调用模型。

Open Ollama and install the local model with `ollama pull qwen3.5:4b`. In the inspector choose **Scene analysis → Public / Tech support → Analyze preview**. Only the currently masked thumbnail and candidate metadata are sent to local Ollama. Visible content can still be read by that service. Review sparkling suggestions individually or choose **Hide N**. Undo with ⌘Z. The model cannot remove masks or export images. Normal editing works offline without a model.

### 比较模型

`./test.sh` 使用本机 OCR 和模拟回复验证选择逻辑，不需要模型。`./evaluate.sh qwen3.5:4b` 使用真实 Ollama 和三张程序绘制的虚构图，分别测试两种分享目的。另用 `./evaluate.sh qwen3.5:4b --extra` 测试中文表单和内部工单。可将参数换成其他受支持的模型标签。测试显示模型摘要、提示版本、建议编号、预期编号、时间、漏项、误报和错误数。若执行失败或与预期不符，脚本返回非零。测试不读取个人图片。已有框的分类测试使用预设坐标。另用 `./evaluate.sh qwen3.5:4b --discover` 验证能否发现原本未标记的住址、框住整段文字并且默认不遮挡。测试结果不代表通用准确率。

## 0.4 · 聊天截图 / Chat screenshots

- 将截图拖到窗口。网址和 IPv4 地址默认遮挡。昵称与头像用虚线标出，默认可见。点击检查栏的叠层图标可选择整类。在「设置 → 类别」可将常用类别设为「总是遮挡」。悬停在框或名称上可查看理由和分数。
- 文字规则识别带协议的网址、常见域名、账号标签、@用户名，以及部分时间标记前的短名称。聊天布局分析会寻找圆形或方形头像旁的短文字，再参考同列排列和重复图案。相同昵称每次出现都会单独标记。各分数代表遮挡建议的强度，无法证明身份或判断公开意愿。
- 图片仅在本机分析，不访问图中的网址。小字、换行网址、特殊字体和非常规布局容易漏检。工具图标也可能被误认成头像。导出前请查看所有保留项，尤其是昵称、头像和图片边缘。「复查成品」只提示中高风险项。

URLs and IPv4 addresses are hidden by default. Nicknames and avatars have dashed outlines until selected. Hover for the reason, use the stack button to change a category, or choose Always Redact in Settings → Categories. Local layout analysis suggests regions without identifying the person. Review the image before sharing.

## 0.3 · 界面语言 / Language

点右上角滑杆图标，在「通用 → 语言」中选择简体中文、English 或跟随系统。菜单栏「Censr → 语言」也能更改。应用记住选择，即时更新工具栏、检查栏、偏好、提示和应用菜单。截图内容、现有编辑、规则偏好和识别语言保持不变。系统权限提示、系统文件对话框等由 macOS 管理。离线演示版使用浏览器语言，也可在滑杆菜单里指定语言。

Choose **Censr → Language** or open the sliders and choose **General → Language**. Select English, 简体中文 or System Default. Your edits and category rules stay in place. This changes the interface only. The screenshot, OCR language settings and macOS dialogs are independent.

- 翻译文件位于 en.lproj 和 zh-Hans.lproj。Localization.swift 负责加载语言资源。两种语言沿用相同类别标识，旧版本的偏好仍然有效。
- 默认采用系统支持的首选语言，无匹配时使用英文。英文和中文界面共用一张虚构的英文截图。

## 窗口操作

应用跟随系统外观与透明度偏好。悬停图标可查看操作名称，悬停识别项可查看判断理由和分数。⌘I 隐藏或显示检查栏。底部眼睛图标用于查看原图。右侧圆形勾选按钮更改遮挡状态，点类别名称可以调整框的大小。类别设置位于滑杆菜单的第二页。图片尺寸和识别方式可从检查栏底部的信息图标查看。通过“文件”菜单可重新打开示例。

## 第一次试用

在「文件 → 打开示例」中选择原版虚构的 Relay 报错图和 7 处预设标注。黑色覆盖的区域会写入 PNG，虚线代表默认保留的候选项。示例无需屏幕录制权限。

1. 默认遮挡 5 处。对比验证码和构建号，试着在右侧取消一个邮箱，或点击叠层图标统一选择同类。右键菜单也有同类操作。
2. 点底部的虚线框图标后拖动，松开鼠标就会添加区域。选中列表行后可扩大或缩小遮挡。右键删除手动框。⌘Z 可撤销当前图片的编辑。
3. 右上角的滑杆按钮可以改截图按键、各等级触发分数和每个类别的偏好。手动决定优先。偏好会保存在本机。分数是启发式策略权重，未校准为概率。
4. 点检查栏右上角的环形箭头会在原图上使用本机引擎，保留人工指定的标注，清空本次撤销历史。“复查成品”只查看覆盖后的图，并允许将发现的中高风险候选添加为遮挡。重复检测仍可能漏掉同一处。
5. 点“复制”或向下箭头。成品是原始尺寸的单层 PNG，透明区域以白底呈现。原始截图文件不会被应用删除。关闭窗口后应用会留在菜单栏，⌘Q 退出。

## 使用自己的图片

- 按 ⌘⇧2 框选屏幕，首次使用需允许屏幕录制并可能需要重开应用。授权失败时可选“打开”、拖入图片，或使用系统快捷键 ⌃⇧⌘4 再回到编辑器按 ⌘V。
- 截图调用系统 screencapture，在权限为 0700 的临时目录中读取选区 PNG 后尝试删除目录。若应用意外退出，文件可能残留。复制成品使用本机剪贴板，原图若由用户手动复制，仍可能出现在系统或第三方剪贴板历史中。
- 分析和导出均在本机执行。优先使用 Apple Vision 中英文文字识别、人脸定位和二维码检测。文字识别请求失败后，如果本机已有 /opt/homebrew/bin/tesseract 或 /usr/local/bin/tesseract，应用会以管道传送图片给本机中英文识别程序。没有可用引擎时可手动画框。规则会根据同一行标签、数字与邮箱格式给出建议。没有联网大模型或多代理调度。
- 只处理单张静态图片，限制为 4000 万像素、最长边 18000 像素以内。新图会替换工作区，建议先保存。当前只提供纯色遮挡。姓名、无标签密码、复杂表格、换行及低清文字均可能漏检。请用虚构数据演示。

## 源码与测试

在安装了 Apple 命令行开发工具的 Mac 上，从本目录执行 `./build.sh`，应用将生成在上级目录。可指定其他路径，例如 `./build.sh ./Censr.app`。修改版本后再次签名可能需要重新授权。执行 `./test.sh` 检查识别、阈值、手动选择、撤销、PNG 像素和再次识别。测试需要可用的 Vision 或英文 Tesseract。系统版本可能影响识别结果。

- Engine.swift 负责文字、人脸、二维码、规则与 PNG 渲染。ChatDetection.swift 负责在缩放后的像素图中定位头像与昵称，再将坐标映射到原图。
- LocalVision.swift 负责缩略图、候选编号、结构化输出校验和本机 Ollama 通信。
- Model.swift 管理编辑状态、偏好、复制和保存。Views.swift 定义 SwiftUI 界面。
- Host.swift 管理窗口、菜单栏、全局热键和截图。Sample.swift 用 Core Text 绘制虚构样图。
- Examples/Example.png 是输入，Protected.png 是默认预设选择的预期成品。

早期版本的本机命令行验证使用 Tesseract 5.5.3。样图中发现 7 个候选，默认选中 5 处。检查了预设框中每个像素和导出尺寸，复查只报告保留的两类信息。命令行环境未能使用 Vision。原生窗口已验证高风险提醒、撤销和检查栏显示与隐藏。实际截图授权、剪贴板和首次截图流程仍需单独验证。这些结果不能代表真实图片的准确率。
