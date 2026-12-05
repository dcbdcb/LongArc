# LongArc 实现评审与后续开发计划

| 项目 | 内容 |
| --- | --- |
| 评审日期 | 2026-12-05 |
| 评审对象 | `entry/src/main/ets` 全部 14 个源文件 + `longarc.db` 4 张表 |
| 对照文档 | `长程_PRD_v1.0.md`、`长程_系统架构设计_v1.0.md`、`长程_详细设计_v1.0.md`、`docs/01`~`docs/06` |
| 评审方式 | 逐文件读码（不依赖真机）+ 用 DevEco 自带 node 24 / tsc 4.9.5 对领域层做类型与逻辑验证 |
| 结论 | 骨架对了、底盘有了，但"计划是活的"这条主链断了三处；MVP 12 项里 2 项完整、3 项部分 |

---

## 一、结论速览

### 1.1 MVP 完成度（PRD 第 13 节 12 项口径）

| # | MVP 项 | 状态 | 说明 |
| --- | --- | --- | --- |
| 1 | 四线建档 | 部分 | 四条线是内置种子（`SeedData.ets:32`），无引导访谈、无里程碑/能力树；新增线只落到观察期 |
| 2 | 领域路线共创简版 | 未开始 | — |
| 3 | 内容上传简版（文件 + 手动） | 未开始 | — |
| 4 | 每日小测 | 未开始 | 无题目实体、无题库 |
| 5 | 即时反馈 + 单次报告 + 反馈转行动 | 未开始 | — |
| 6 | 今日卡片 | 部分 | App 内驾驶舱完整（P1）；桌面/锁屏服务卡片未做 |
| 7 | 一键完成 | 部分 | App 内一键完成 + 撤销可用；卡片/通知一键完成未做 |
| 8 | 晚间闭环 | **完成** | 四问 + 卡点分类 + 策略 + 降档建议（本地规则版） |
| 9 | AI 重排 | 未开始 | 无 AI 网关；"明日调整"也只写不读（见 5.2） |
| 10 | 基础周复盘 | 未开始 | 无周完成率统计，查看记录页只是流水 |
| 11 | 康复本地记录（含时长与同步状态占位） | 未开始 | — |
| 12 | 应用内番茄钟（软专注） | 未开始 | — |

**打分**：2/12 完整、3/12 部分。若按"能跑通的用户旅程"算，已覆盖 3 条：今日驾驶舱打卡、查看记录、晚间闭环。

### 1.2 三个结构性断点（比缺功能更要紧）

| 编号 | 断点 | 后果 |
| --- | --- | --- |
| A | 每日任务由 `createSeedTasks()` 写死 4 条固定任务 | 新增的战线只有建档当天一条任务，之后永不出现；一切"排程"都无落地处 |
| B | 三档任务只有 `MINIMUM` 一档 | PRD FR-2.2 的保底/标准/冲刺在数据上不存在，"降档"没有起点 |
| C | `plan_adjustments` 只写不读 | 晚间闭环第 4 步空转，FR-2.4「计划回写」缺失，用户确认了个寂寞 |

### 1.3 两个真 bug（会直接被用户看到）

| 编号 | 现象 | 证据 |
| --- | --- | --- |
| P-01 | 新增一条战线后，右上角显示「0 / 4」而进度条按 5 条算（或反之），两处口径不一致 | `Index.ets:148` 用 `cards.length`（仅活跃），`DashboardViewModel.ets:215` 用 `tasks.length`（全部） |
| P-02 | "连续 N 天"其实是"累计完成次数"：不判断是否隔天，断签也不归零 | `DashboardViewModel.ets:129` 直接 `streak + 1`，无 `StreakPolicy` |

### 1.4 建议

先做 **第 6 步：任务生成引擎 v1**（同时修 A、B、P-01/P-02）。它一步就把"新增战线→明天有任务→三档可降"打通，是后面所有步骤的地基；详见第六、七节。

---

## 二、现状盘点

### 2.1 代码地图

| 层 | 文件 | 职责 | 行数 |
| --- | --- | --- | --- |
| 领域模型 | `model/Goal.ets` | `GoalType`/`GoalStatus`/`TaskLevel`、`Goal`、`DailyTask`、中文文案 | 117 |
| 领域模型 | `model/SeedData.ets` | `todayString()`、四线种子、四条固定任务 | 140 |
| 领域规则 | `model/Capacity.ets` | 周负荷、容量校验、类型启发式判定、表单校验 | 244 |
| 领域模型 | `model/Checkin.ets` | `Blocker`、`Checkin`、`PlanAdjustment`、分隔符编解码 | 184 |
| 领域规则 | `model/CoachRules.ets` | 卡点分类、策略库、教练文案、`downgrade`、明日调整 | 229 |
| 数据 | `data/LongArcRepository.ets` | RDB 打开/建表/种子/CRUD/4 表映射 | 455 |
| VM | `viewmodel/DashboardViewModel.ets` | 卡片组装、完成/撤销、进度 | 247 |
| VM | `viewmodel/HistoryViewModel.ets` | 完成记录按日期分组 | 168 |
| VM | `viewmodel/AddGoalViewModel.ets` | 表单 → Goal/DailyTask → 落库 | 132 |
| VM | `viewmodel/CheckinViewModel.ets` | 闭环五步编排（本地版） | 220 |
| 页面 | `pages/Index.ets` | P1 今日驾驶舱 | 314 |
| 页面 | `pages/History.ets` | 查看记录 | 197 |
| 页面 | `pages/AddGoal.ets` | P7 新增事项 | 452 |
| 页面 | `pages/Checkin.ets` | P6 晚间闭环 | 442 |
| 组件 | `components/GoalCard.ets` | 战线卡（色条/进度环/完成按钮） | 131 |

依赖方向：`pages → viewmodel → data → model`，方向是对的（页面无 SQL、模型无 `@kit`）。

### 2.2 数据层现状 vs 详细设计

| 项 | 详细设计 | 现状 | 判定 |
| --- | --- | --- | --- |
| 实体数 | 19 张表（7.1） | 4 张：`goals`/`daily_tasks`/`checkins`/`plan_adjustments` | 部分 |
| 库名 | `longarc.db` | `longarc.db` | 一致 |
| 安全级别 | `SecurityLevel.S3` | `S1`（`LongArcRepository.ets:117`） | 待补 |
| 迁移 | `Migrations.migrate` + `setVersion` 逐版升级 | 仅 `CREATE TABLE IF NOT EXISTS`，无版本号 | 待补（第 6 步必需） |
| 分布式 | `distributionMode=SINGLE_VERSION` + `schema.json` | 未配置 | 待补（第 20 步） |
| 事务 | 批量写包事务 | 单条 `insert` 自动提交 | 待补 |
| 幂等 | `checkinId = date`、唯一索引 | 已做（`idx_checkin_date`） | **达标** |
| KV 状态仓 | 番茄态/卡片快照/同步队列 | 无 | 待补 |

### 2.3 已经跑通的三条用户旅程

1. **今日打卡**：`Index.aboutToAppear → vm.load → repository.init/ensureTasksForDate/loadGoals/loadTasks → buildCards → GoalCard`，点完成写 `daily_tasks.completed_at` 与 `goals.streak`，杀进程重进仍在。
2. **查看记录**：`loadCompletedTasks`（`completed_at > 0`，按 `task_date DESC, completed_at DESC`）→ VM 一次扫描分组 → 按天渲染。
3. **晚间闭环**：四问 → `saveCheckin` → `classifyBlockers` → `strategyFor` → `buildCoachText` → `buildTomorrowAdjustments` → 用户确认后 `applied=1`。

---

## 三、需求覆盖度评审

判定口径：**完成** = 验收标准可在真机走通；**部分** = 有实现但缺关键一环；**未开始** = 无代码。

### FR-1 目标建档与新增

| 需求 | 优先级 | 现状 | 证据 | 判定 |
| --- | --- | --- | --- | --- |
| 1.1 初始四线建档 | P0 | 硬编码四线，含类型/预算/保底分钟；无访谈、无里程碑、无能力树 | `SeedData.ets:32` | 部分 |
| 1.2 新增战线三入口 | P0 | 仅 App 内「+ 新增」；卡片长按、小艺未做 | `Index.ets:157` | 部分 |
| 1.3 AI 三问 | P0 | 三问字段都有（结果/截止日/周小时），但是静态表单，非对话 | `AddGoal.ets:202-291` | 部分 |
| 1.4 目标类型判定 | P0 | 关键词启发式 + 手动覆盖（点过即锁定，不再被覆盖） | `Capacity.ets:149`、`AddGoal.ets:340` | **完成** |
| 1.5 容量校验 | P0 | 有 1.1 系数与超载提示，但（a）公式用"申报周小时"求和，非"时长×频次+复习"；（b）三条降级选项是纯文字，点了不能执行 | `Capacity.ets:100`、`AddGoal.ets:370` | 部分 |
| 1.6 生命周期状态机 | P0 | 只有枚举；无转移函数；观察线永不转活跃/归档；暂停冻结未实现 | `Goal.ets:33` | 未开始 |

### FR-2 动态排程

| 需求 | 优先级 | 现状 | 判定 |
| --- | --- | --- | --- |
| 2.1 周计划生成 | P0 | 无 | 未开始 |
| 2.2 每日三档任务 | P0 | 只有 `MINIMUM` 一档，动作来自种子常量 | 未开始（断点 B） |
| 2.3 冲突协调 | P1 | 无 | 未开始 |
| 2.4 计划回写 | P0 | 建议写进 `plan_adjustments.applied=1`，但无人读取；次日任务仍由种子生成 | 未开始（断点 C） |

### FR-3 执行与记录

| 需求 | 优先级 | 现状 | 判定 |
| --- | --- | --- | --- |
| 3.1 卡片一键完成 | P0 | App 内完成/撤销可用；桌面卡片未做 | 部分 |
| 3.2 专注计时 | P1 | 无 | 未开始 |
| 3.3 小艺语音记录 | P1 | 无 | 未开始 |
| 3.4 / 3.6 手表跟练 | P1 | 无手表 HAP | 未开始 |
| 3.5 量化指标录入 | P0 | **一键完成把 `actualValue` 直接置为 `targetValue`**，没有题数/错因/疼痛/角度/时长的输入通道 | 未开始（`DashboardViewModel.ets:98`） |

### FR-4 每日闭环

| 需求 | 优先级 | 现状 | 判定 |
| --- | --- | --- | --- |
| 4.1 结构化四问 | P0 | 四问齐全，预勾选当日已完成项，重进可回显 | **完成** |
| 4.2 卡点分类 | P0 | 五类 + 关键词推断，用户手选优先 | **完成**（规则版） |
| 4.3 策略映射 | P0 | 每类 2 条可执行策略，无空泛鼓励文案 | **完成**（规则版） |
| 4.4 降级而非批评 | P0 | 文案与 `downgrade` 正确，但（a）调整不落到次日任务；（b）"连续 1/2/3 天"三档规则未实现 | 部分 |

### FR-5 ~ FR-14

| 需求域 | 现状 | 说明 |
| --- | --- | --- |
| FR-5 知识资产与 SRS | 未开始 | 无 `KnowledgeItem`/`Sm2Scheduler` |
| FR-6 复盘与洞察 | 未开始 | 查看记录页只到"流水"层，无周完成率/雷达 |
| FR-7 多端与系统能力 | 未开始 | 无卡片/元服务/小艺/分布式同步 |
| FR-8 设置与隐私 | 未开始 | 周预算写死 32h；无设置页、无导出备份、无授权分层 |
| FR-9 路线共创 | 未开始 | 无能力树/路线实体 |
| FR-10 上传解析 | 未开始 | — |
| FR-11/12 测评与反馈 | 未开始 | — |
| FR-13 康复同步 | 未开始 | 连"本地记录 + 同步状态占位"都没有 |
| FR-14 番茄专注 | 未开始 | 无状态机、无实况窗 |

---

## 四、正确性与工程质量问题清单

严重度：**高** = 用户可见的错误或数据错；**中** = 现在能忍、往下一定返工；**低** = 整洁度。

| 编号 | 严重度 | 问题 | 证据 | 建议 |
| --- | --- | --- | --- | --- |
| P-01 | 高 | 进度口径不一致（见 1.3） | `Index.ets:148` / `DashboardViewModel.ets:215` | 统一为"仅活跃战线"口径，`progress()` 用卡片数当分母 |
| P-02 | 高 | `streak` 实为累计次数，断签不归零，撤销会把 `lastCompletedDate` 清空 | `DashboardViewModel.ets:129`、`:192` | 引入 `StreakPolicy.onTaskCompleted/effectiveStreak`（详细设计 6.3） |
| P-03 | 高 | 新战线不参与每日任务生成（断点 A） | `LongArcRepository.ets:172` | 任务生成改为按活跃战线驱动（第 6 步） |
| P-04 | 高 | 明日调整不生效（断点 C） | `CheckinViewModel.ets:190` | 增加 `ScheduleService.adjustForSignals` + 次日生成时消费调整（第 7 步） |
| P-05 | 中 | 每个 VM 各自 `new LongArcRepository()` 并各自 `init()`：重复建表、重复种子检查，无单一写入口 | `DashboardViewModel.ets:40`、`CheckinViewModel.ets:70`、`AddGoalViewModel.ets:52`、`HistoryViewModel.ets:44` | 第 10 步引入 `ServiceContainer` + 单例仓储 |
| P-06 | 中 | `blockers` 用竖线/分号分隔符编码，备注里出现这两个字符会被**静默替换成空格**，数据丢失且无告警 | `Checkin.ets:135-143` | 改回 JSON（ArkTS 用 `JSON.stringify` 写出、读入用显式字段校验，不用 `as`） |
| P-07 | 中 | 只有 4 张表，无迁移版本号；下一次加列/加表没有安全路径 | `LongArcRepository.ets:124-128` | 第 6 步加 `Migrations` + `store.version` |
| P-08 | 中 | 闭环提交后"提交"按钮消失（`if (!this.hasCheckin)`），今天想改卡点只能改库 | `Checkin.ets:297` | 改为"再次编辑"入口，`saveCheckin` 本就是幂等 upsert |
| P-09 | 中 | 卡点只支持 1 条，PRD 的 `blockers[]` 与数据模型都是多条 | `Checkin.ets:111` | 改为列表 + 增删 |
| P-10 | 中 | 错误处理全是泛化中文，无错误码、无日志；`hilog` 只在 `EntryAbility` | 全仓 | 第 10 步统一 `Result/ErrCode` + 关键路径 `hilog` |
| P-11 | 低 | 无自动化测试，`src/test` 还是模板占位用例 | `entry/src/test/LocalUnit.test.ets` | 建立"纯领域层本地断言"（第 6 步起，见 6.3） |
| P-12 | 低 | 主题色/类型名在两处重复实现（`DashboardViewModel.themeColor` 与 `HistoryViewModel.colorOfType`；`goalTypeName` 与 `Checkin.ets:437` 的 `goalTypeNameShort`） | — | 收到 `model/Goal.ets` 一处 |
| P-13 | 低 | `daily_tasks` 无 `task_date` 索引；数据量小暂不痛 | `LongArcRepository.ets:55` | 迁移时补索引 |

**没有发现的问题**（值得肯定）：

- 分层方向正确：页面零 SQL、模型零 `@kit`，所以领域层能被本地工具链验证（见 6.3）。
- 幂等做对了：`checkinId = checkin-${date}` + 唯一索引；`ON_CONFLICT_REPLACE` 的 upsert 用法正确。
- ForEach key 拼可变字段、`alignSelf(ItemAlign.Stretch)` 色条、父容器定宽后再用 `width('100%')`——前面 7 个坑都留了注释，是真实的经验沉淀。
- 降级不阻断：AI 缺失时用本地文案兜底，闭环主链不依赖外部能力。

---

## 五、三个结构性断点（深讲）

### 5.1 断点 A：任务生成被种子数据写死

```text
Index.loadData
  → vm.load                 (DashboardViewModel.ets:51)
    → repository.ensureTasksForDate(today)      (LongArcRepository.ets:158)
      → createSeedTasks(date)                   (SeedData.ets:87)   ← 硬编码 4 条
```

`createSeedTasks` 里的 `goalId` 是常量 `goal-law` / `goal-rehab` / `goal-ai` / `goal-tcm`，动作文本也是常量。因此：

- 新增战线 `goal-custom-1699…` 今天能显示（`AddGoalViewModel.ets:110` 建档时补了一条任务），但**第 2 天起再也不会出现**；
- 明天、后天、任意一天的任务，永远是那四条固定动作，与用户改过的任何东西无关；
- `Goal.dailyMinMinutes`、`type`、`deadline` 这些字段在生成任务时**完全没被读**——它们目前只是"档案字段"。

这正是"计划是活的"这个产品定位的反面。也是为什么先做第 6 步：**把 `createSeedTasks(date)` 换成 `ScheduleEngine.generateDay(date, goals, signals)`**，让任务从战线档案推导出来。改完这一处，`capacity`、`type`、`status` 才真正开始参与业务。

### 5.2 断点 C：明日调整只写不读

```
Checkin.submit → buildTomorrowAdjustments → 返回给页面展示
Checkin.onApply → repository.saveAdjustment(applied=1)   (CheckinViewModel.ets:190)
                                                        ↓
                                     ……没有任何代码读它
```

`loadAppliedAdjustments()` 只在闭环页读出来**显示**"明日已有 N 条调整生效"（`Checkin.ets:367`），驾驶舱和任务生成都不读。所以用户看到的"明日按保底版执行"是**假的承诺**——明天的任务照旧是种子标准动作。

修法（第 7 步）：生成 `date` 当天任务时，先查 `plan_adjustments where adjust_date = date and applied = 1`，按 `goalId` 把任务档位改成 `toLevel`；同时保留 `adjustmentId` 到任务行上（`DailyTask.adjustmentId`，详细设计 3.2 有该字段），这样"一键撤销"才有依据。

### 5.3 断点 D（架构债）：没有服务层，仓储被四处 new

详细设计 2.2 要求 `ServiceContainer` + 端口注入，现状是每个 VM 自己 `new LongArcRepository()` 并各自 `init()`。今天不出问题的原因是 `getRdbStore` 对同一配置返回同一个 store，且 `CREATE TABLE IF NOT EXISTS` 幂等。但往下会连撞三件事：

1. **事务没有归属**：第 6 步要"生成 N 条任务 + M 条调整"原子写，没有服务层就没有事务边界；
2. **同步/备份没有单一出口**：第 20 步要挂 `dataChange`、第 11 步要导出备份，必须只有一个写入口；
3. **测试无法注入**：领域层单测要注入内存仓储，VM 内部 `new` 让这做不到。

所以第 10 步做服务层，但**不是现在**——先把功能逻辑写对，再用一次重构收口，避免同时改"逻辑 + 结构"两件事。

---

## 六、开发计划

### 6.1 分阶段路线图

阶段划分原则：**A 段让主链真实成立**（不新增页面，只让已有页面说真话）；**B 段补 MVP 功能面**；**C 段接平台能力**（受资质/审批约束，放最后）。

#### 阶段 A：主干打通（MVP 的"骨架变真"）

| 步骤 | 目标 | 覆盖需求 | 主要改动 | 学习文档 |
| --- | --- | --- | --- | --- |
| 第 6 步 | 任务生成引擎 v1：按活跃战线生成三档任务，替换种子任务；补迁移机制 | FR-2.1/2.2、修 P-01/P-02/P-03/P-07 | 新增 `domain/schedule/{ScheduleEngine,GoalTypeStrategy,CapacityChecker,StreakPolicy}`、`data/Migrations`；`daily_tasks` 加列（`source`/`estimated_minutes`/`adjustment_id`/`version`）；`DashboardViewModel` 改口径 | `08_任务生成引擎_学习说明.md` || 第 7 步 | 明日调整真正生效 + 一键撤销 | FR-2.4、FR-4.4、修 P-04 | 新增 `ScheduleService.adjustForSignals/undoAdjustment`；生成任务时消费 `applied=1`；闭环页加"撤销" | `09_明日调整生效_学习说明.md` |
| 第 8 步 | 生命周期状态机 + 连续天数 + 周完成率统计 | FR-1.6、FR-6.3、修 P-02 | `GoalLifecycleMachine`、`StreakPolicy`、`stats` 聚合查询（周完成率）；驾驶舱/设置页加暂停/恢复/归档入口 | `10_生命周期与连续天数_学习说明.md` |
| 第 9 步 | 设置页 P8 + `UserSettings` | FR-8.1 | `SettingsService` + Preferences/KV 缓存；周预算、安静时段、通知分级；容量校验改读设置 | `11_设置与周预算_学习说明.md` |
| 第 10 步 | 服务层与依赖注入 + 统一错误通道 | 架构 2.2、修 P-05/P-06/P-10 | `base/{Result,ErrCode,Logger}`、`ServiceContainer`、仓储单例、JSON 序列化替换分隔符 | `12_服务层与错误通道_学习说明.md` |
| 第 11 步 | 数据可靠性：S3 + 事务 + 加密导出/导入备份 | FR-8.2、架构 7.1.3、修 P-07 | `RdbManager` 重构、`inTransaction` 模板、`BackupCodec`（AES + 口令） | `13_数据可靠性与备份_学习说明.md` |

#### 阶段 B：MVP 功能面

| 步骤 | 目标 | 覆盖需求 | 学习文档 |
| --- | --- | --- | --- |
| 第 12 步 | 桌面卡片通道：快照 KV + `onAddForm/onUpdateForm/onFormEvent` + 卡片一键完成 | FR-7.1、FR-3.1 | `14_服务卡片_学习说明.md` |
| 第 13 步 | 番茄软专注：状态机（绝对时间戳）+ 实况窗 + 代理提醒 + P10 | FR-14.1/14.2/14.9（软专注） | `15_番茄专注_学习说明.md` |
| 第 14 步 | 周复盘 v1：周完成率、四线投入、趋势简版 + 下周计划确认 | FR-6.1、FR-6.3 | `16_周复盘_学习说明.md` |
| 第 15 步 | 量化指标录入 + 康复本地记录（含时长/同步状态占位）+ P9 | FR-3.5、FR-5.4、FR-13 占位 | `17_量化指标与康复记录_学习说明.md` |
| 第 16 步 | 路线共创简版：能力树模板 + 焦点节点 + 手动调整（P2） | FR-9.1/9.3/9.5/9.7 | `18_路线共创简版_学习说明.md` |
| 第 17 步 | 内容上传简版 + 待确认区（P3） | FR-10.1/10.3/10.4 | `19_内容上传与待确认区_学习说明.md` |
| 第 18 步 | 每日小测 + 评分反馈 + 反馈转行动（P4/P5） | FR-11.1/11.7、FR-12.1~12.3/12.6 | `20_每日小测与反馈_学习说明.md` |
| 第 19 步 | AI 网关（L1/L3）+ 预算护栏 + 教练/卡点接真 AI | FR-4、架构 6 | `21_AI网关_学习说明.md` |
| 第 20 步 | 多端同步：单版本分布式表 + KV + `dataChange` | FR-7.3 | `22_多端同步_学习说明.md` |

#### 阶段 C：V1.1 平台能力（前置条件满足后再排）

| 项 | 阻塞条件 |
| --- | --- |
| 健康写入（FR-13） | 资质审批（约 10 + 15 工作日）、企业主体 |
| 屏幕时间锁定（FR-14.3~14.5） | ACL 仅企业开发者可申请 |
| 小艺端插件（FR-7.2） | 小艺平台智能体上架 |
| 手表 HAP + Wear P2P（FR-3.4/3.6） | 手表工程与真机 |
| SRS/周测/自适应（FR-5.2/11.2/11.6） | 需第 18 步的题目实体 |
| RAG 答疑（FR-5.3） | 需第 17 步的材料实体 |

### 6.2 每一步的"完成定义"（DoD）

一步算完成，必须同时满足：

1. **逻辑先过**：纯领域逻辑用本地断言跑通（见 6.3），并把断言清单写进文档；
2. **ArkTS 自查**：无 `any`、无 `!` 非空断言、不用 `JSON.parse` + `as`、`@State` 不用联合类型（用空对象 + `show` 标记）、`width('100%')` 的父容器必须有确定宽度、`ForEach` key 含可变字段；
3. **迁移向后兼容**：老库能原地升级，不删库重建；`IF NOT EXISTS` 不能让新列漏掉（用 `store.version` 判断）；
4. **失败有降级**：新增的外部能力（AI/卡片/提醒）失败时主流程不断；
5. **学习说明写完**：`docs/0X_主题_学习说明.md`，固定六节：这一步做了什么 / 目录结构变化 / 逐文件代码讲解 / 数据流 / 与《详细设计》的差异说明 / 真机验证清单；
6. **验证清单可执行**：每条都是"点哪里、看什么、期望什么"，不写"测试通过"。

### 6.3 三级验证手段（这是本次评审的额外收获）

本机没有 `hvigorw`、`ohpm`、`node`（PATH 里都没有），所以**不能在这里编译 HarmonyOS 工程**。但 DevEco Studio 自带工具链可用：

| 级别 | 手段 | 能验什么 | 不能验什么 |
| --- | --- | --- | --- |
| L1 本地类型检查 | 把 `model/*.ets` 复制为 `.ts`，用 DevEco 自带 `tsc 4.9.5 --strict --noEmit` 编译 | 类型错误、接口不匹配、枚举误用 | ArkTS 专有限制（`any`/`!`/对象字面量规则）、`@kit` API 用法 |
| L2 本地逻辑断言 | 复制为 `.ts` 后用 `tsc --module commonjs` 编译，再用 DevEco 自带 `node 24` 跑断言脚本 | 纯函数业务规则（容量、降档、卡点分类、排程、连续天数） | UI 渲染、数据库、路由 |
| L3 真机验证 | 你在 DevEco 编译 → 装机 → 按清单点 | 全部 | — |

本次已跑通 L1/L2：5 个模型文件 `--strict` 零错误；断言确认 `checkCapacity`（15h/阈值 35.2）、`inferGoalType`（法考→DEADLINE、康复→DAILY_RIGID）、`downgrade(SPRINT)→STANDARD`、`tomorrowString('2026-12-31')→2027-01-01`、`buildTomorrowAdjustments` 生成 `adj-g1-2026-12-06` 均符合预期。

> 这两个脚本建议固化成 `tools/domain-check/`（不进 `entry` 构建），每步改领域逻辑前后各跑一次。它验的是"复制出来的 `.ts`"，所以**必须与 `.ets` 逐字一致**——脚本里做复制时不要改内容，只改 import 说明符。

### 6.4 依赖关系

```text
第6步(任务生成) ──┬─→ 第7步(调整生效) ──→ 第14步(周复盘)
                 ├─→ 第8步(状态机/连续天数) ──→ 第14步
                 ├─→ 第12步(卡片，要按活跃线生成快照)
                 └─→ 第13步(番茄，要选当前任务)
第9步(设置) ──→ 第6/7/8步的预算与安静时段取值
第10步(服务层) ──→ 第20步(同步)、第11步(备份)、第19步(AI)
第15步(量化/康复) ──→ 第18步(测评可复用指标) ──→ 阶段C 健康写入
```

---

## 七、下一步：第 6 步拆解（建议立刻开始）

**目标**：让"今天有哪些任务"由战线档案推导，而不是由一段常量决定；同时把三档任务补齐、把进度口径与连续天数修对。

### 任务清单

| # | 任务 | 落点 | 备注 |
| --- | --- | --- | --- |
| 1 | 新增 `domain/schedule/ScheduleEngine.ets`：`generateDay(date, goals, signals) -> DailyPlan` | 新文件，零 `@kit` | 先实现纯逻辑，不碰数据库 |
| 2 | 四个 `GoalTypeStrategy`：DEADLINE 倒排取题量、DAILY_RIGID 固定处方、PROJECT 取里程碑、MEMORY 取复习量 | `domain/schedule/strategies/` | 每类只算 `action/targetValue/unit/level/estimatedMinutes` |
| 3 | `MINIMUM/STANDARD/SPRINT` 三档按倍数生成（如标准 = 保底 × 2、冲刺 × 3，或按类型自定义表） | 同上 | 倍数进 `constants/`，不散落 |
| 4 | `StreakPolicy`：`onTaskCompleted` / `effectiveStreak`（断签归零、暂停冻结） | `domain/lifecycle/StreakPolicy.ets` | 替换 `DashboardViewModel.ets:129` 的 `+1` |
| 5 | `Migrations`：`store.version` 0→1，`daily_tasks` 加 `source`/`estimated_minutes`/`adjustment_id`/`version` 四列 + `task_date` 索引 | `data/Migrations.ets` | 老库升级路径要在真机验 |
| 6 | `LongArcRepository` 改造：删掉 `ensureTasksForDate` 里的 `createSeedTasks`，改调引擎；新增 `replaceTasksForDate`（事务内先删未完成再写） | `LongArcRepository.ets:158` | 已完成的历史任务不重写 |
| 7 | `DashboardViewModel`：进度分母改卡片数；`completeTask` 用 `StreakPolicy`；`buildCards` 显示档位与预计时长 | `DashboardViewModel.ets` | 修 P-01/P-02 |
| 8 | `GoalCard` 增加档位切换（保底/标准/冲刺三选一），让三档在 UI 上可见 | `GoalCard.ets` | 只用 `@Prop` + 回调，不改状态管理架构 |
| 9 | 本地断言：四类型各生成 1 条任务、三档倍数正确、断签归零、暂停冻结、已完成任务不被覆盖 | `tools/domain-check/` | 先跑通再交你真机 |
| 10 | 学习说明 `docs/08_任务生成引擎_学习说明.md` | — | 六节模板 + 真机清单 |

### 预期效果（真机可见）

- 新增一条战线（如"学吉他"）→ 明天打开驾驶舱，它出现在卡片里，带自己的保底动作与档位；
- 卡片上能切保底/标准/冲刺，切完关掉 App 再进来仍是切完的档位；
- 「连续 N 天」在隔天完成时 +1，断一天归零，暂停期间不变；
- 右上角进度与进度条永远一致。

### 本步风险点（会提前告诉你）

- `daily_tasks` 加列必须走迁移；直接改 `CREATE TABLE` 对老库无效（`IF NOT EXISTS` 会跳过），这是 docs/06 里踩过的同类坑；
- 三档任务会让同一天出现 3 条同 `goalId` 的记录吗？**不会**——设计是"一条任务带一个 `level` 字段 + 三档备选值"，切换档位是 update 同一条行，不是插入三条。这一点会在文档里用图讲清；
- 第一版信号只接"昨日完成率/连续未完成/精力"，睡眠与日历空闲留空（未授权时按 `null` 走默认分支）。

---

## 八、需要你确认的决策

| # | 决策点 | 我的建议 | 影响 |
| --- | --- | --- | --- |
| 1 | 下一步起点 | **第 6 步任务生成引擎** | 它同时修 3 个断点/缺陷；替代方案是先修 bug（P-01/P-02）再动结构，收益小、返工多 |
| 2 | 周预算与法考截止日默认值 | 周预算 32h、法考 `2027-09-12` 作为可配置占位（PRD 开放问题 1） | 排程倒排要用；第 9 步改设置页即可覆盖 |
| 3 | 是否允许新增 `tools/domain-check/` | 允许（纯本地校验脚本，不进构建、不影响打包） | 让我在本机先验证逻辑，减少你真机返工次数 |
| 4 | 是否现在就拆 HSP（`common`/`data`/`ai`/`integration`） | **暂不拆**，先按目录对齐依赖方向 | 拆模块要改 `build-profile.json5` 与全部 import，收益在多人协作时才显现；第 20 步同步前再评估 |
| 5 | 三档倍数 | 标准 = 保底 × 2、冲刺 = 保底 × 3，DEADLINE/MEMORY 用题型而不是倍数 | 便于教学与验证；后续可在设置页调 |

---

## 九、附录：本次评审怎么做的（可复核）

1. 读 PRD 全 638 行、架构设计全 529 行、详细设计第 1~4 节与第 6.1~6.3、19、20 节。
2. 逐文件读 `entry/src/main/ets` 14 个源文件（约 3.7k 行含注释），比对字段名、表名、状态迁移、幂等键。
3. 汇总 `docs/01`~`06` 里已记录的差异与坑，避免重复踩（结论：文档诚实记录了自己与详细设计的 21 处差异，本评审不重复计分，只标注"哪些差异现在必须还"）。
4. 用 DevEco 自带工具链做 L1/L2 验证：
   - node：`D:\harmonytool\DevEco Studio\tools\node\node.exe`（v24.14.1）
   - tsc：`D:\harmonytool\DevEco Studio\tools\hvigor\hvigor\node_modules\typescript\bin\tsc`（4.9.5）
   - 方式：复制 `.ets → .ts`（内容不改）→ `tsc --strict --noEmit` 类型检查 → `tsc --module commonjs` 编译 → `node` 跑断言。
5. 未做的事：未编译 ArkTS 工程（本机无 `hvigorw`/`ohpm`）、未上真机、未做性能测试。所有"完成/部分"判定基于代码阅读与本地断言，真机结论以你的验证为准。

---

## 十、执行进度

| 步骤 | 状态 | 产出 | 待你验证 |
| --- | --- | --- | --- |
| 第 6 步 任务生成引擎 | **代码完成，待真机** | `domain/schedule/*`、`domain/lifecycle/StreakPolicy`、`data/{Schema,Migrations}`、`service/ScheduleService`、VM/页面改造 | `docs/08` 第六节 A/B/C/D 四组清单（含老库覆盖安装） |
| 第 7 步 明日调整生效 | 未开始 | — | — |
| 第 8 步 生命周期与连续天数 | 未开始（连续天数部分已随第 6 步完成） | — | — |
| 第 9 步 设置与周预算 | 未开始 | — | — |
| 第 10 步 服务层与错误通道 | 部分提前（`ScheduleService` 已落地并采用构造注入） | — | — |

**第 6 步执行过程中额外发现并修复的问题**（已记入 `docs/02` 008~012）：

- 进度分母两套口径（008）
- 连续天数实为累计次数（009）
- 每日任务写死、新战线第二天消失（010）
- 新增战线的截止日期没落库（011）
- 老库加列不生效，需要版本化迁移（012）

**第 6 步的本地验证结果**（不是真机结论）：

- 领域层 + 数据层 + 服务层共 24 个 `.ets` 复制为 `.ts` 后，`tsc --strict` 零错误（`@kit` 用桩声明）；
- 32 条逻辑断言全部通过：日期跨年/跨月、四类型 × 标准档目标量、连续未完成→全保底、低精力→学习降保底而康复不变、昨日全完成→冲刺、容量超载→全保底 + 提示、三档换算（10/15/20 题）、连续天数五条分支（+1 / 幂等 / 重置 / 暂停冻结 / 撤销回退 / 断签归零）。
