/**
 * 目标（战线）与每日任务领域模型
 *
 * 对应设计文档：
 * - PRD FR-1.4 目标类型判定、FR-1.6 生命周期状态机、FR-2.2 每日三档任务
 * - 详细设计 3.1 枚举、3.2 核心实体接口、7.1 DDL
 *
 * 这一层刻意不依赖任何 @kit.*，是纯 TypeScript 定义。
 * 好处：领域规则可以在 Node 环境下单测，将来拆成 common HSP 时无需改动。
 *
 * 第 6 步新增的字段（对应一次数据库迁移 v0→v1）：
 * - Goal.baseAction / deadline / priority / weeklyFrequency：排程引擎的输入
 * - DailyTask.baseTarget / estimatedMinutes / source / adjustmentId / version
 */

/**
 * 目标类型（FR-1.4）
 * 四种战线性质完全不同，排程策略也不同：
 * - DEADLINE    硬截止型（法考）：倒排 + 真题闭环
 * - DAILY_RIGID 每日刚性型（体态康复）：连续不断签，只降档
 * - PROJECT     项目复利型（学习 AI）：里程碑 + 产出物
 * - MEMORY      记忆积累型（学习中医）：间隔重复优先
 */
export enum GoalType {
  DEADLINE = 'DEADLINE',
  DAILY_RIGID = 'DAILY_RIGID',
  PROJECT = 'PROJECT',
  MEMORY = 'MEMORY'
}

/**
 * 生命周期状态（FR-1.6）
 * 只有 ACTIVE 的战线参与每日排程；
 * PAUSED 时连续天数冻结，不算断签。
 */
export enum GoalStatus {
  OBSERVATION = 'OBSERVATION',
  ACTIVE = 'ACTIVE',
  PAUSED = 'PAUSED',
  ARCHIVED = 'ARCHIVED'
}

/**
 * 每日任务档位（FR-2.2）
 * 同一条战线每天给出三档动作，按昨日完成率与体感推荐档位。
 */
export enum TaskLevel {
  MINIMUM = 'MINIMUM',
  STANDARD = 'STANDARD',
  SPRINT = 'SPRINT'
}

/**
 * 任务来源（详细设计 3.1 TaskSource）
 * - AI：排程引擎生成，下次重新排程可以覆盖它
 * - MANUAL：用户手动切过档位，重新排程时**不许**覆盖（尊重用户选择）
 */
export enum TaskSource {
  AI = 'AI',
  MANUAL = 'MANUAL'
}

/**
 * 战线实体
 * 字段与详细设计 7.1 Goal 表的列一一对应，后续接 RDB 时可直接映射。
 */
export interface Goal {
  goalId: string;
  name: string;
  type: GoalType;
  status: GoalStatus;
  weeklyBudgetHours: number;   // 每周可投入小时数，用于容量校验（FR-1.5）
  dailyMinMinutes: number;     // 每天保底最小分钟数
  baseAction: string;          // 每日最小动作模板（排程引擎据此生成三档任务）
  deadline: number;            // 硬截止时间戳，0 = 无硬截止
  priority: number;            // 优先级，1 最高；排序与容量降级取舍用
  weeklyFrequency: number;     // 每周频次 1~7
  streak: number;              // 连续完成天数
  lastCompletedDate: string;   // 上次完成日期 yyyy-MM-dd，空串表示尚未完成
  updatedAt: number;           // 更新时间戳，分布式表解冲突列
}

/**
 * 每日任务实体
 * 对应详细设计 7.1 DailyTask 表。
 *
 * 三档任务的存储方式（重要，容易误解）：
 * 一天一条任务，用 level 字段表示"今天按哪一档走"，而不是插三条行。
 * 切换档位 = 更新同一行的 level/targetValue/estimatedMinutes，
 * 这样"完成判定、撤销、历史记录"都只需处理一行，不会出现三份记录。
 */
export interface DailyTask {
  taskId: string;
  goalId: string;
  date: string;                // yyyy-MM-dd
  level: TaskLevel;            // 保底 / 标准 / 冲刺
  action: string;              // 今日最小动作，例如 "刑法真题"
  baseTarget: number;          // 保底档目标量（切档时按它 × 倍率重算 targetValue）
  targetValue: number;         // 当前档位目标量
  actualValue: number;         // 实际完成量
  unit: string;                // 单位：题 / 分钟 / 张 / 个
  estimatedMinutes: number;    // 当前档位预计时长
  completedAt: number;         // 完成时间戳，0 表示未完成
  source: TaskSource;          // AI 生成 / 用户手动调档
  adjustmentId: string;        // 生效的明日调整 id（第 7 步用）
  version: number;             // 排程版本号，用于追溯"这次是谁排的"
  updatedAt: number;
}

/**
 * 战线类型的中文显示文案
 * 集中放在模型层，避免散落在各个页面里硬编码。
 */
export function goalTypeName(type: GoalType): string {
  switch (type) {
    case GoalType.DEADLINE:
      return '硬截止';
    case GoalType.DAILY_RIGID:
      return '每日刚性';
    case GoalType.PROJECT:
      return '项目复利';
    case GoalType.MEMORY:
      return '记忆积累';
    default:
      return '未知';
  }
}

/**
 * 档位的中文显示文案
 */
export function taskLevelName(level: TaskLevel): string {
  switch (level) {
    case TaskLevel.MINIMUM:
      return '保底';
    case TaskLevel.STANDARD:
      return '标准';
    case TaskLevel.SPRINT:
      return '冲刺';
    default:
      return '未知';
  }
}

/** 生命周期状态中文文案（第 8 步的状态机与设置页会用到） */
export function goalStatusName(status: GoalStatus): string {  switch (status) {
    case GoalStatus.OBSERVATION:
      return '观察期';
    case GoalStatus.ACTIVE:
      return '活跃';
    case GoalStatus.PAUSED:
      return '已暂停';
    case GoalStatus.ARCHIVED:
      return '已归档';
    default:
      return '未知';
  }
}

/**
 * 四种战线的主题色（唯一定义处）
 *
 * 第 1~5 步这个 switch 在 DashboardViewModel 和 HistoryViewModel 各写了一份，
 * 加类型时要改两处、颜色容易不同步（评审 P-12）。收到模型层后，
 * 页面只拿色值、不判断类型。
 */
export function themeColorFor(type: GoalType): string {
  switch (type) {
    case GoalType.DEADLINE:
      return '#D94841';
    case GoalType.DAILY_RIGID:
      return '#2E7D5B';
    case GoalType.PROJECT:
      return '#2B6CB0';
    case GoalType.MEMORY:
      return '#8B5E3C';
    default:
      return '#64748B';
  }
}

// ── 不可变更新助手 ──────────────────────────────────────────
// ArkTS 严格模式不支持对象展开 `{...goal}`，所以"改一个字段"必须显式重建对象。
// 若在各处手写十几个字段的重建，加一个字段就要改十处（这一步加 4 个字段就是教训）。
// 统一收在这里：字段变了只改这里，调用方语义也更清楚。

/** 只改连续天数相关字段 */
export function withStreak(
  goal: Goal,
  streak: number,
  lastCompletedDate: string,
  updatedAt: number
): Goal {
  return {
    goalId: goal.goalId,
    name: goal.name,
    type: goal.type,
    status: goal.status,
    weeklyBudgetHours: goal.weeklyBudgetHours,
    dailyMinMinutes: goal.dailyMinMinutes,
    baseAction: goal.baseAction,
    deadline: goal.deadline,
    priority: goal.priority,
    weeklyFrequency: goal.weeklyFrequency,
    streak: streak,
    lastCompletedDate: lastCompletedDate,
    updatedAt: updatedAt
  };
}

/** 只改状态（第 8 步状态机用） */
export function withStatus(goal: Goal, status: GoalStatus, updatedAt: number): Goal {
  return {
    goalId: goal.goalId,
    name: goal.name,
    type: goal.type,
    status: status,
    weeklyBudgetHours: goal.weeklyBudgetHours,
    dailyMinMinutes: goal.dailyMinMinutes,
    baseAction: goal.baseAction,
    deadline: goal.deadline,
    priority: goal.priority,
    weeklyFrequency: goal.weeklyFrequency,
    streak: goal.streak,
    lastCompletedDate: goal.lastCompletedDate,
    updatedAt: updatedAt
  };
}

/** 改任务的完成量 / 完成时间 */
export function taskWithProgress(
  task: DailyTask,
  actualValue: number,
  completedAt: number,
  updatedAt: number
): DailyTask {
  return {
    taskId: task.taskId,
    goalId: task.goalId,
    date: task.date,
    level: task.level,
    action: task.action,
    baseTarget: task.baseTarget,
    targetValue: task.targetValue,
    actualValue: actualValue,
    unit: task.unit,
    estimatedMinutes: task.estimatedMinutes,
    completedAt: completedAt,
    source: task.source,
    adjustmentId: task.adjustmentId,
    version: task.version,
    updatedAt: updatedAt
  };
}

/** 改任务的档位（目标量与时长由 LevelPolicy 算好后传进来） */
export function taskWithLevel(  task: DailyTask,
  level: TaskLevel,
  targetValue: number,
  estimatedMinutes: number,
  source: TaskSource,
  updatedAt: number
): DailyTask {
  return {
    taskId: task.taskId,
    goalId: task.goalId,
    date: task.date,
    level: level,
    action: task.action,
    baseTarget: task.baseTarget,
    targetValue: targetValue,
    actualValue: task.actualValue,
    unit: task.unit,
    estimatedMinutes: estimatedMinutes,
    completedAt: task.completedAt,
    source: source,
    adjustmentId: task.adjustmentId,
    version: task.version,
    updatedAt: updatedAt
  };
}

/**
 * 用"重新排程算出来的任务"刷新一条已有任务。
 *
 * 保留：taskId（历史记录的 key）、actualValue、version+1。
 * 覆盖：档位、动作、目标量、单位、预计时长。
 * 用于"用户没手动调过档位、也还没完成"的行 —— 已完成的行绝不能被刷掉。
 */
export function taskFromPlan(existing: DailyTask, planned: DailyTask, updatedAt: number): DailyTask {
  return {
    taskId: existing.taskId,
    goalId: planned.goalId,
    date: planned.date,
    level: planned.level,
    action: planned.action,
    baseTarget: planned.baseTarget,
    targetValue: planned.targetValue,
    actualValue: existing.actualValue,
    unit: planned.unit,
    estimatedMinutes: planned.estimatedMinutes,
    completedAt: existing.completedAt,
    source: TaskSource.AI,
    adjustmentId: planned.adjustmentId,
    version: existing.version + 1,
    updatedAt: updatedAt
  };
}
