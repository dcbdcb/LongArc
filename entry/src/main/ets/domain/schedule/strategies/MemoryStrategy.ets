/**
 * 记忆积累型策略（MEMORY，学习中医）
 *
 * 逻辑（详细设计 6.1 表格第四行）：
 * SRS 到期卡片优先；没有到期卡就做新内容。
 *
 * 第 6 步还没有 SRS（第 18 步才有），所以走降级分支：
 * 用"每日保底分钟数"当目标量，单位分钟。
 * 等 SRS 上线后，ctx.dueCardCount >= 0 的分支自动生效，这个文件只改一处。
 */

import { Goal } from '../../../model/Goal';
import { GoalTypeStrategy, ScheduleContext, TaskCandidate } from '../GoalTypeStrategy';

export class MemoryStrategy implements GoalTypeStrategy {
  pick(goal: Goal, date: string, ctx: ScheduleContext): TaskCandidate {
    if (ctx.dueCardCount >= 0) {
      const count: number = ctx.dueCardCount > 0 ? ctx.dueCardCount : 5;
      return {
        goalId: goal.goalId,
        action: `${goal.baseAction}（到期复习）`,
        baseTarget: count,
        unit: '张',
        baseMinutes: goal.dailyMinMinutes,
        reason: `SRS 到期 ${count} 张，遗忘曲线优先`
      };
    }
    const minutes: number = goal.dailyMinMinutes > 0 ? goal.dailyMinMinutes : 10;
    return {
      goalId: goal.goalId,
      action: goal.baseAction,
      baseTarget: minutes,
      unit: '分钟',
      baseMinutes: minutes,
      reason: '暂无到期卡片，按每日积累量推进'
    };
  }
}
