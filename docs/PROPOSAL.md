# MoonBit 激光切割与绘图仪路径优化引擎（moonlaser） · 项目申报书

**1、项目名称**

MoonBit 激光切割与绘图仪路径优化引擎（moonlaser）

**2、项目简介**

`moonlaser` 是一个纯 MoonBit 实现的 2D 激光切割与矢量绘图仪路径优化及切缝补偿引擎，核心库零 FFI、零第三方依赖，可编译 `native`、`wasm`、`wasm-gc` 与 `js` 四个后端。项目完整贯通 **SVG 物理单位换算（`mm`/`cm`/`in`/`pt`/`pc`/`px`、`viewBox` 与 `preserveAspectRatio`）→ 毫米制几何预处理与精密切缝补偿 → Inside-First 拓扑排序 → GRBL `G21` 毫米制 G-code 生成与尺寸核验** 闭环。18 项单元与端到端尺寸不变量测试在 `wasm` / `wasm-gc` / `js` / `native` 四个目标全部通过，Apache-2.0 许可。

**3、项目方向，通用性说明**

属「工具库 + 数据处理 + 开发者工具」方向的基础几何与 CAM 工具库。不同 CAD/矢量软件导出的 SVG 单位与 `viewBox` 比例各异，在激光切割、刻字机、PCB 轮廓铣削与绘图仪场景中，必须先把图元精确换算至物理毫米并匹配切缝补偿与内外顺序。经 `mooncakes.io` 与 GitHub 检索确认，MoonBit 生态尚无同类激光/绘图仪路径优化与切缝补偿实现。

**4、预期使用场景**

场景一：跨软件/跨单位 CAD 图纸直出毫米制 G-code。自动解析 `width="100mm" viewBox="0 0 200 160"`（`0.5 mm/u`）或 `width="4in" height="3in"`（`101.6x76.2 mm`）等缩放与英制图纸，输出真实物理毫米 `G21` 刀路并通过切割包围盒尺寸核验。

场景二：拼接件与木盒板材激光切割。对相邻零件的共享共线边做一维区间合并去重，防止同一条边被激光切两次导致碳化烧焦（内置夹具实测消除 13 段重线、节省 270 mm 切长）。

场景三：精密结构件与机械垫片加工。自动识别外轮廓与内孔嵌套层级，在物理毫米坐标系下外轮廓外扩 `+kerf/2`、内孔内缩 `-kerf/2`，并严格按 Inside-First 拓扑顺序先切内孔再切外框，防止零件提前掉入蜂窝板。

场景四：绘图仪与多图层矢量线稿输出。按 SVG 图层顺序执行隐线消除（线段对上层闭合多边形布尔差集裁剪），并通过双向最近邻 + 2-opt 缩短空程（5 组夹具实测空程缩短 40.736%–58.236%）。

**5、拟实现的核心功能**

- 物理单位与视口换算：完整支持 `mm`/`cm`/`in`/`pt`/`pc`/`px`（含 `--dpi` 与 `--unit-mm` 覆盖）、非零原点 `viewBox` 与 `preserveAspectRatio`（`meet`/`slice`/`none`），导出时统一附带 `mm` 单位以保证无损往返解析。
- SVG 全几何解析与导出：支持 `<path>`（`M/m/L/l/H/h/V/v/Z/z/C/c/Q/q/S/s/T/t/A/a`）、基本图元与嵌套 `<g transform>` 变换，支持生成切割 SVG 及红线空程可视化叠加 SVG。
- 几何预处理与精密切缝补偿：共线共享边区间去重、内外轮廓切缝偏置（含 Miter Limit 倒角降级）、防掉落微连接桥（Tab Bridges）、图层隐线消除与 Douglas-Peucker 抽稀。
- 拓扑路径规划与 GRBL G-code 尺寸核验：端点合并 `line_merge`、严格 Inside-First 依赖安全最近邻 + 闭合环入口点旋转 + 2-opt 排序，以及带 `cut_width x cut_height` 实测包围盒校验的 GRBL `G21` G-code 输出与 `--json` 报告。

**6、是否为原创项目、移植项目或参考已有开源项目**

本项目为 100% 原创纯 MoonBit 实现。工程功能与工作流理念参考成熟生态工具 `vpype` 与 `Clipper2`，未复制或翻译其任何源码；全部 2D 几何内核、SVG 物理单位解析与视口矩阵映射、共线区间去重、偏置算法、隐线裁剪、拓扑排序及 G-code 尺寸校验器均为自主编写。

**7、参考项目名称、来源链接和许可证**

- 参考项目一：`vpype`（来源：https://github.com/abey79/vpype ，MIT 许可证）——参考矢量路径合并、排序与隐线消除工作流概念。
- 参考项目二：`Clipper2`（来源：https://github.com/AngusJohnson/Clipper2 ，BSL-1.0 许可证）——参考切缝偏置与 Miter Limit 概念。

**8、GitHub 仓库链接**

https://github.com/uiwcvb/moonlaser
