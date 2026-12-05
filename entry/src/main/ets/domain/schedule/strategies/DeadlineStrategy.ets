/**
 * 硬截止型策略（DEADLINE，法考）
 *
 * 逻辑（对应详细设计 6.1 表格第一行）：
 * 距截止越近，真题量越大 —— 这就是 PRD 说的"倒排"。
 * 分档只用整数天数，不引入"剩余复习轮次"这类还没数据的概念。
 *
 * 数量表是拍出来的第一版参数（会写进学习文档），后续接 AI 或按科目薄弱度调整时，
 * 只改这个表，不改引擎。
 */

import { Goal } from '../../../model/Goal';
import { GoalTypeStrategy, ScheduleContext, TaskCandidate } from '../GoalTypeStrategy';

/** 距截止天数 → 保底题量 */
function quantityForDays(days: number): number {
  if (days < 0) {
    return 10;          // 没设截止日：按常规量
  }
  if (days <= 7) {
    return 30;
  }
  if (days <= 14) {
    return 25;
  }
  if (days <= 30) {
    return 20;
  }
  if (days <= 90) {
    return 15;
  }
  return 10;
}

export class DeadlineStrategy implements GoalTypeStrategy {
  pick(goal: Goal, date: string, ctx: ScheduleContext): TaskCandidate {
    const days: number = ctx.daysToDeadline;
    const quantity: number = quantityForDays(days);
    const reason: string = days < 0
      ? '未设截止日，按常规真题量'
      : `距截止 ${days} 天，倒排到 ${quantity} 题`;
    return {
      goalId: goal.goalId,
      action: goal.baseAction,
      baseTarget: quantity,
      unit: '题',
      baseMinutes: goal.dailyMinMinutes,
      reason: reason
    };
  }
}
