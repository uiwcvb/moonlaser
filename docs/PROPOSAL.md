# 项目申报书 — moonlaser

## 基本信息

- **项目名称**：`moonlaser`
- **仓库地址**：`https://github.com/uiwcvb/moonlaser`
- **开源协议**：Apache-2.0
- **参赛方向**：2026 MoonBit 国产基础软件开源大赛 - 12月黑客松（新项目申报）

## 项目简介

`moonlaser` 是一个纯 MoonBit 实现的 **激光切割与矢量绘图仪路径优化及切缝补偿引擎**（核心库零 FFI、零第三方依赖，可编译 `native` / `wasm` / `wasm-gc` / `js`）。

针对实际激光切割与 CNC 绘图仪工作流中的四大工程痛点提供端到端解决方案：

1. **共享边重线去重（Overcut Removal）**：对相邻零件共线重叠边进行规范化投影与一维区间合并，防止激光重复切割烧焦板材。
2. **切缝补偿与微连接桥（Kerf Compensation & Tab Bridges）**：基于嵌套深度自动识别外轮廓与内孔，外轮廓外扩 `+kerf/2`、内孔内缩 `-kerf/2`（带 Miter Limit 斜接/倒角降级），并支持按间距自动切出防掉落微连接桥。
3. **图层隐线消除（Hidden-Line Occlusion）**：按绘图顺序执行线段对上层闭合多边形的布尔差集裁剪，将多层遮挡图形转换为干净的单线稿。
4. **Inside-First 拓扑排序 + 双向 TSP 优化 + GRBL G-code 校验输出**：严格保证内孔先于外轮廓切割，结合闭合环入口点旋转、双向最近邻与依赖安全 2-opt 缩短空程，最后输出并通过 GRBL 安全不变量校验。

## 实测数据与验证结果

- **全目标检查与测试**：`moon check --deny-warn --target all` 零警告通过；`moon test --deny-warn` 在 `native`、`wasm-gc`、`js` 三个后端均 **13/13 全部通过**。
- **真实 SVG 夹具实测**（`moon run cmd/main -- benchmark`）：
  - `finger_joint_box.svg`：消除 **13 段共享重线（节省 270 mm 切长）**，空程 `668.986 mm -> 381.347 mm`（**-42.996%**），`Inside-First = true`。
  - `mechanical_gasket.svg`：空程 `913.697 mm -> 424.33 mm`（**-53.559%**），`Inside-First = true`。
  - `overlapping_buildings.svg`：隐线裁剪 + 排序后空程 `1122.636 mm -> 468.859 mm`（**-58.236%**），`Inside-First = true`。

## 原创性声明

本项目为 **100% 原创**，所有几何内核、SVG 解析/导出、共线区间去重、切缝偏置、隐线消除、拓扑 TSP 排序及 GRBL G-code 校验器均由纯 MoonBit 自主编写，经 `mooncakes.io` 与 GitHub `language:MoonBit` 查重确认无同类激光路径优化/切缝补偿引擎。
