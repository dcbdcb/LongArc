/**
 * 每日刚性型策略（DAILY_RIGID，体态康复）
 *
 * 逻辑（详细设计 6.1 表格第二行）：
 * 动作处方固定，只调时长，绝不因为"今天状态差"就断签。
 * 所以这里的目标量就是分钟数，三档换算也是分钟数（10 / 15 / 20 分钟）。
 *
 * 疼痛分 ≥7 → 保底版的规则属于第 15 步（康复记录有了疼痛评分之后），
 * 现在没有数据源，不假装有。
 */

import { Goal } from '../../../model/Goal';
import { GoalTypeStrategy, ScheduleContext, TaskCandidate } from '../GoalTypeStrategy';

export class DailyRigidStrategy implements GoalTypeStrategy {
  pick(goal: Goal, date: string, ctx: ScheduleContext): TaskCandidate {
    const minutes: number = goal.dailyMinMinutes > 0 ? goal.dailyMinMinutes : 10;
    return {
      goalId: goal.goalId,
      action: goal.baseAction,
      baseTarget: minutes,
      unit: '分钟',
      baseMinutes: minutes,
      reason: '每日刚性：动作不变，只调时长'
    };
  }
}
