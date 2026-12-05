/**
 * 排程引擎（详细设计 6.1 ScheduleEngine）
 *
 * 输入：日期 + 全部战线 + 今日信号 + 周预算
 * 输出：DailyPlan（每条活跃战线一条已定档位的任务 + 容量校验结果 + 一句提示）
 *
 * 六步流程严格对应详细设计 6.1 伪代码：
 *   1. 过滤非 ACTIVE 战线（观察/暂停/归档不排）
 *   2. 每条线交给自己的策略算出"保底候选"
 *   3. 容量校验：周占用 > 预算 × 1.1 时，今天整体按保底走
 *   4. 信号修正：连续未完成 / 低精力 / 睡眠不足 / 日历空闲 → 降档
 *   5. 排序：priority → deadline → 类型权重
 *   6. 落成 DailyTask 数组（source=AI，version=1）
 *
 * 两条实现纪律：
 * - 本文件零 @kit 依赖，输入输出都是普通对象，可在 Node 下直接跑断言；
 * - 不做任何数据库读写（持久化在 service/ScheduleService），便于单测与替换。
 */

import { DailyTask, Goal, GoalStatus, GoalType, TaskLevel, TaskSource } from '../../model/Goal';
import { DailyPlan, ScheduleSignals } from '../../model/Plan';
import { CapacityResult, checkCapacity } from '../../model/Capacity';
import { daysBetween, timestampToDate } from '../../model/DateUtil';
import { ScheduleContext, TaskCandidate, emptyContext } from './GoalTypeStrategy';
import { strategyFor } from './StrategyRegistry';
import { LevelPlan, planForLevel } from './LevelPolicy';

/** 引擎输入 */
export interface EngineInput {
  date: string;
  goals: Goal[];
  signals: ScheduleSignals;
  budgetHours: number;
}

/** 学习类：未授权到睡眠数据时，低睡眠只降这些，康复不动（PRD 8.2） */
function isLearning(type: GoalType): boolean {
  return type === GoalType.DEADLINE || type === GoalType.PROJECT || type === GoalType.MEMORY;
}

/** 排序权重：同优先级同截止日时，硬截止 > 刚性 > 项目 > 记忆 */
function typeWeight(type: GoalType): number {
  if (type === GoalType.DEADLINE) {
    return 3;
  }
  if (type === GoalType.DAILY_RIGID) {
    return 2;
  }
  if (type === GoalType.PROJECT) {
    return 2;
  }
  return 1;
}

export class ScheduleEngine {
  /**
   * 生成某一天的排程。
   *
   * 注意：这里返回的 DailyTask 还没落库，actualValue=0、completedAt=0。
   * 是否覆盖数据库里已有的行，由 ScheduleService 决定（已完成的行不许被冲掉）。
   */
  generateDay(input: EngineInput): DailyPlan {
    // ── 1. 过滤：只有 ACTIVE 参与排程（FR-1.6 / 8.1）──────
    const active: Goal[] = input.goals.filter((g: Goal) => g.status === GoalStatus.ACTIVE);

    // ── 3. 容量校验（放在算任务之前：超载时当天整体降保底）──
    // 注意传的是全部战线，不是 active：CapacityChecker 只统计 ACTIVE + OBSERVATION，
    // 与「新增事项」页的容量口径保持一致（观察线也占时间，不能被绕过）。
    const capacity: CapacityResult = checkCapacity(input.goals, 0, input.budgetHours);
    const overloaded: boolean = capacity.overloaded;

    // ── 5. 排序 ─────────────────────────────────────────
    const ordered: Goal[] = active.slice();
    ordered.sort((a: Goal, b: Goal): number => this.compareGoal(a, b));

    const tasks: DailyTask[] = [];

    for (const goal of ordered) {
      // ── 2. 策略算保底候选 ───────────────────────────
      const ctx: ScheduleContext = this.buildContext(goal, input.date);
      const candidate: TaskCandidate = strategyFor(goal.type).pick(goal, input.date, ctx);

      // ── 4. 定档位（信号修正）────────────────────────
      const level: TaskLevel = this.recommendLevel(goal, input.signals, overloaded);

      // ── 6. 按档位换算目标量与时长 ────────────────────
      const plan: LevelPlan = planForLevel(goal, candidate.baseTarget, candidate.baseMinutes, level);

      tasks.push({
        taskId: `task-${goal.goalId}-${input.date}`,
        goalId: goal.goalId,
        date: input.date,
        level: level,
        action: candidate.action,
        baseTarget: candidate.baseTarget,
        targetValue: plan.targetValue,
        actualValue: 0,
        unit: candidate.unit,
        estimatedMinutes: plan.estimatedMinutes,
        completedAt: 0,
        source: TaskSource.AI,
        adjustmentId: '',
        version: 1,
        updatedAt: Date.now()
      });
    }

    return {
      date: input.date,
      tasks: tasks,
      capacity: capacity,
      note: overloaded
        ? `本周排了 ${capacity.totalHours.toFixed(1)} 小时，超过预算 ${capacity.thresholdHours.toFixed(1)} 小时，今天先按保底走。`
        : ''
    };
  }

  /**
   * 排序：priority 升序（1 最高）→ 有截止日的靠前 → 类型权重降序
   * 用稳定的三步比较而不是给每个 Goal 算一个分数，便于解释"为什么这条排前面"。
   */
  private compareGoal(a: Goal, b: Goal): number {
    if (a.priority !== b.priority) {
      return a.priority - b.priority;
    }
    const aDeadline: number = a.deadline > 0 ? a.deadline : Number.MAX_SAFE_INTEGER;
    const bDeadline: number = b.deadline > 0 ? b.deadline : Number.MAX_SAFE_INTEGER;
    if (aDeadline !== bDeadline) {
      return aDeadline - bDeadline;
    }
    return typeWeight(b.type) - typeWeight(a.type);
  }

  /** 每个策略需要的上下文：截止天数、到期卡数、焦点节点 */
  private buildContext(goal: Goal, date: string): ScheduleContext {
    const ctx: ScheduleContext = emptyContext();
    if (goal.deadline > 0) {
      const deadlineDate: string = timestampToDate(goal.deadline);
      ctx.daysToDeadline = daysBetween(date, deadlineDate);
    }
    return ctx;
  }

  /**
   * 推荐档位（PRD 2.2「按昨日完成率与体感自动推荐」+ 8.2 调整规则）
   *
   * 判定顺序即优先级，前面的条件会直接否决后面的：
   * 1. 容量超载 → 保底
   * 2. 连续未完成 ≥1 天 → 保底（PRD 8.2 第一行：次日降至保底版，不额外提醒）
   * 3. 日历空闲 <30 分钟 → 保底（只做保底动作）
   * 4. 低精力 / 睡眠<6h → 学习类降一档（保底），康复类保持标准
   * 5. 昨天全完成且精力好 → 冲刺
   * 6. 昨天完成率 <60% → 保底
   * 7. 其余 → 标准
   *
   * "降一档"从标准降到保底，而不是从冲刺降到标准：因为默认档就是标准，
   * 信号修正的语义是"今天要不要减量"，不是"今天要不要加量"。
   */
  private recommendLevel(goal: Goal, signals: ScheduleSignals, overloaded: boolean): TaskLevel {
    if (overloaded) {
      return TaskLevel.MINIMUM;
    }
    if (signals.consecutiveMissed >= 1) {
      return TaskLevel.MINIMUM;
    }
    if (signals.freeMinutes >= 0 && signals.freeMinutes < 30) {
      return TaskLevel.MINIMUM;
    }

    const lowEnergy: boolean = signals.energy <= 2;
    const shortSleep: boolean = signals.sleepHours >= 0 && signals.sleepHours < 6;
    if (lowEnergy || shortSleep) {
      if (isLearning(goal.type)) {
        return TaskLevel.MINIMUM;
      }
      return TaskLevel.STANDARD;   // 康复类：睡眠差不减量，不断签
    }

    if (signals.yesterdayCompletionRate >= 1 && signals.energy >= 4) {
      return TaskLevel.SPRINT;
    }
    if (signals.yesterdayCompletionRate < 0.6) {
      return TaskLevel.MINIMUM;
    }
    return TaskLevel.STANDARD;
  }
}
