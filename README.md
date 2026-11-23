# OpenReader

一个原生 SwiftUI 阅读器，支持导入 TXT 与 PDF，并按页阅读。

## 功能

- 导入 TXT / PDF，文件复制到应用本地后离线阅读
- 左右滑动、点击页面两侧、底部按钮或键盘方向键翻页
- 自动记住阅读进度，再次打开时回到上次位置
- TXT 横屏自动切换为双栏：同一页的文字内容与页码保持不变，只改变排布
- 调整字号或行距时重新分页，并保持阅读锚点
- 文本分页在后台执行，切换布局时界面保持可响应
- TXT 阅读设置：可调字号、三档行距、纸张 / 青笺 / 夜色三种主题
- PDF 按页渲染并缓存相邻页面，支持常见页面旋转
- 最近阅读书库、PDF 首页封面、删除与继续阅读
- 浅色 / 深色系统外观自适应，所有数据仅保存在本机

## 运行

1. 使用 Xcode 27.2 或更高版本打开 `OpenReader.xcodeproj`
2. 选择 `OpenReader` scheme 与目标设备
3. 运行

项目支持 iPhone、iPad、Mac 与 visionOS 目标。

## TXT 编码

读取时会依次尝试 UTF-8、带 BOM 的 UTF-16/UTF-32，并自动检测
GB18030、Big5 等常见中文编码；无法识别时会提示另存为 UTF-8。

## 结构

- `OpenReader/Views`：书库、阅读器、翻页交互与设置界面
- `OpenReader/Services`：文档存储、文本解码与 Core Text 分页、PDF 渲染
- `OpenReader/Models`：文档模型、阅读状态与主题
