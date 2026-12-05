/**
 * 排程策略接口（详细设计 6.1 GoalTypeStrategy）
 *
 * 这是"策略模式"在 ArkTS 里的写法：
 * - 接口只声明 pick()，四类战线各写一个 class 实现它
 * - 引擎只依赖接口，不 switch 具体类型；将来加"健身型""语言型"只加一个文件
 *
 * 为什么不把四个策略写成一个 switch 函数：
 * 现在四类的差异只有"量怎么算"，看起来 switch 更短。但往下（第 7、8 步）每类会
 * 长出各自的东西：DEADLINE 要看薄弱科目、PROJECT 要看路线里程碑、MEMORY 要看
 * SRS 到期。用一个文件装四套逻辑，会变成三百行的巨型 switch。
 */

import { Goal } from '../../model/Goal';

/**
 * 一条候选任务（未定档位的"保底版"）
 *
 * 注意目标量叫 baseTarget 而不是 targetValue：
 * 它是保底档的量，三档的换算交给 LevelPolicy（保底/标准/冲刺 → ×1/×1.5/×2）。
 * 这样策略只负责"今天该练多少才合理"，不负责"用户今天想使多大劲"。
 */
export interface TaskCandidate {
  goalId: string;
  action: string;        // 动作模板，例如"刑法真题"
  baseTarget: number;    // 保底档目标量
  unit: string;          // 题 / 分钟 / 张 / 个
  baseMinutes: number;   // 保底档预计时长
  reason: string;        // 为什么是這個量（可追溯，PRD 10.4）
}

/** 策略上下文：策略需要的、但不在 Goal 里的信息 */
export interface ScheduleContext {
  daysToDeadline: number;   // -1 = 无硬截止或未设截止日
  dueCardCount: number;     // SRS 到期卡数，-1 = 还没有 SRS 数据（第 18 步接入）
  focusNodeName: string;    // 能力树焦点节点名，空串 = 还没有路线（第 16 步接入）
}

/** 四类战线共同遵守的契约 */
export interface GoalTypeStrategy {
  pick(goal: Goal, date: string, ctx: ScheduleContext): TaskCandidate;
}

/** 默认上下文：还没有接入 deadline/路线/SRS 时的安全值 */
export function emptyContext(): ScheduleContext {
  return { daysToDeadline: -1, dueCardCount: -1, focusNodeName: '' };
}
