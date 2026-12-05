/**
 * 项目复利型策略（PROJECT，学习 AI）
 *
 * 逻辑（详细设计 6.1 表格第三行）：
 * 每天推进"一个"可交付的小增量，靠里程碑累积，而不是按小时计。
 * 因此目标量恒为 1，三档只改预计投入时长（LevelPolicy 里对 PROJECT 做了特判）。
 *
 * 第 16 步接入路线共创后，这里的 action 会换成"焦点节点的下一个未完成里程碑"，
 * 现在先用战线档案里的 baseAction 兜底。
 */

import { Goal } from '../../../model/Goal';
import { GoalTypeStrategy, ScheduleContext, TaskCandidate } from '../GoalTypeStrategy';

export class ProjectStrategy implements GoalTypeStrategy {
  pick(goal: Goal, date: string, ctx: ScheduleContext): TaskCandidate {
    const hasNode: boolean = ctx.focusNodeName.length > 0;
    return {
      goalId: goal.goalId,
      action: hasNode ? ctx.focusNodeName : goal.baseAction,
      baseTarget: 1,
      unit: '个',
      baseMinutes: goal.dailyMinMinutes,
      reason: hasNode ? '推进当前焦点节点' : '推进一个可运行的小增量'
    };
  }
}
