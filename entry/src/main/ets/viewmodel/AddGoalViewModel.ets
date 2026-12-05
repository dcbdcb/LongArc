/**
 * P7 新增事项 ViewModel
 *
 * 对应 PRD P7「新增事项」与 FR-1.2/1.3/1.4/1.5/1.6。
 * 职责：
 * - 持有表单的可变状态（页面用 @State 镜像，这里做数据加工）
 * - 把表单输入构造成 Goal + DailyTask 领域对象
 * - 调仓储写入 RDB
 *
 * 为什么表单状态也放 VM：
 * 「输入 → 领域对象」的映射（比如 weeklyHours 存到哪个字段、
 * 新线默认什么状态）是业务规则，不该散落在页面的 onclick 里。
 *
 * 分层依赖：pages/AddGoal → AddGoalViewModel → LongArcRepository → model
 */

import { common } from '@kit.AbilityKit';
import { Goal, GoalType, GoalStatus, DailyTask, TaskLevel } from '../model/Goal';
import { todayString } from '../model/SeedData';
import { LongArcRepository } from '../data/LongArcRepository';
import {
  DEFAULT_WEEKLY_BUDGET_HOURS, CapacityResult, checkCapacity,
  ValidationResult, validateForm
} from '../model/Capacity';

/**
 * 表单提交结果
 * success 为 false 时带 message 供页面提示，避免页面自己拼业务文案。
 */
export interface SubmitResult {
  success: boolean;
  message: string;
}

/** 表单输入（页面每次 onChange 更新，提交时一次性传给 VM） */
export interface GoalFormInput {
  name: string;
  weeklyHours: number;
  dailyMinutes: number;
  action: string;
  deadline: string;
  type: GoalType;
}

export class AddGoalViewModel {
  /** 已有战线：页面顶部展示，也让容量校验拿到当前负载 */
  goals: Goal[] = [];

  /** 周预算：从领域常量取，P8 设置页做完后改为可配置 */
  readonly budgetHours: number = DEFAULT_WEEKLY_BUDGET_HOURS;

  private repository: LongArcRepository = new LongArcRepository();

  /** 异步加载已有战线（打开库 + 读取） */
  async load(context: common.UIAbilityContext): Promise<void> {
    await this.repository.init(context);
    this.goals = await this.repository.loadGoals();
  }

  /** 校验表单：直接转发给领域层，VM 不重复写规则 */
  validate(input: GoalFormInput): ValidationResult {
    return validateForm(
      input.name, input.weeklyHours, input.dailyMinutes,
      input.action, input.deadline
    );
  }

  /** 容量校验：把当前战线 + 新线小时数交给领域层计算 */
  capacity(newHours: number): CapacityResult {
    return checkCapacity(this.goals, newHours, this.budgetHours);
  }

  /**
   * 提交新增战线。
   *
   * 两个设计要点：
   * 1. 新线状态设为 OBSERVATION（FR-1.6）——新增后先进观察期，
   *    不进每日驾驶舱，也不参与容量占用。这符合"避免冲动添加毁掉节奏"。
   *    观察期达标转 ACTIVE 的逻辑属于后续阶段。
   * 2. 同时写一条今天的保底任务。虽然观察线不进驾驶舱，
   *    但任务先备好，将来转 ACTIVE 后立刻可用，且能验证数据真的落库。
   *
   * goalId 用时间戳生成，保证唯一且稳定（不用数据库自增，
   * 这样换设备同步时 ID 不会冲突）。
   */
  async submit(context: common.UIAbilityContext, input: GoalFormInput): Promise<SubmitResult> {
    // 二次校验：防止页面绕过校验直接调 submit（比如快速连续点击）
    const check: ValidationResult = this.validate(input);
    if (!check.valid) {
      return { success: false, message: '表单信息不完整，请检查标红的输入项' };
    }

    await this.load(context);
    const now: number = Date.now();
    const goalId: string = `goal-custom-${now}`;
    const date: string = todayString();

    const goal: Goal = {
      goalId: goalId,
      name: input.name.trim(),
      type: input.type,
      status: GoalStatus.OBSERVATION,
      weeklyBudgetHours: input.weeklyHours,
      dailyMinMinutes: input.dailyMinutes,
      streak: 0,
      lastCompletedDate: '',
      updatedAt: now
    };

    const task: DailyTask = {
      taskId: `task-${goalId}-${date}`,
      goalId: goalId,
      date: date,
      level: TaskLevel.MINIMUM,
      action: input.action.trim(),
      targetValue: input.dailyMinutes,
      actualValue: 0,
      unit: '分钟',
      completedAt: 0,
      updatedAt: now
    };

    await this.repository.saveGoal(goal);
    await this.repository.saveTask(task);
    this.goals = await this.repository.loadGoals();

    return {
      success: true,
      message: '已加入观察期，暂不进入每日驾驶舱'
    };
  }
}
