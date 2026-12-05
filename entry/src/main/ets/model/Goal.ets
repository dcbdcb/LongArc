/**
 * 目标（战线）领域模型
 *
 * 对应设计文档：
 * - PRD FR-1.4 目标类型判定
 * - PRD FR-1.6 生命周期状态机
 * - 详细设计 5.1 / 7.1 Goal 实体
 *
 * 这一层刻意不依赖任何 @kit.*，是纯 TypeScript 定义。
 * 好处：领域规则可以在 Node 环境下单测，将来拆成 common HSP 时无需改动。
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
 * 战线实体
 * 字段与详细设计 7.2 中 Goal 表的列一一对应，后续接 RDB 时可直接映射。
 */
export interface Goal {
  goalId: string;
  name: string;
  type: GoalType;
  status: GoalStatus;
  weeklyBudgetHours: number;   // 每周可投入小时数，用于容量校验（FR-1.5）
  dailyMinMinutes: number;     // 每天保底最小分钟数
  streak: number;              // 连续完成天数
  lastCompletedDate: string;   // 上次完成日期 yyyy-MM-dd，空串表示尚未完成
  updatedAt: number;           // 更新时间戳，分布式表解冲突列
}

/**
 * 每日任务实体
 * 对应详细设计 7.2 中 DailyTask 表。
 * 本步骤只用内存数据，下一步会落到 RelationalStore。
 */
export interface DailyTask {
  taskId: string;
  goalId: string;
  date: string;                // yyyy-MM-dd
  level: TaskLevel;            // 保底 / 标准 / 冲刺
  action: string;              // 今日最小动作，例如 "法考刑法真题 40 题"
  targetValue: number;         // 目标量
  actualValue: number;         // 实际完成量
  unit: string;                // 单位：题 / 分钟 / 张
  completedAt: number;         // 完成时间戳，0 表示未完成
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
