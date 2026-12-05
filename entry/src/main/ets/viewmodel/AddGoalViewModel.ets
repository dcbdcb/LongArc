/**
 * P7 新增事项 ViewModel
 *
 * 对应 PRD P7「新增事项」与 FR-1.2/1.3/1.4/1.5/1.6。
 * 职责：
 * - 持有表单的可加工状态，把输入构造成 Goal 领域对象
 * - 调仓储写入 RDB
 *
 * 第 6 步的变化（新战线以前"建完就消失"，见评审断点 A）：
 * - 保存 baseAction / deadline / priority / weeklyFrequency —— 排程引擎要靠这四个字段
 *   算"明天这条线做什么、做多少"。以前表单收了截止日期却没存，等于白填。
 * - 不再预写当天任务：任务由排程引擎按档案生成，建档时插一条会让同一天出现两套数据。
 * - 支持"立即进入驾驶舱"：观察期线不进驾驶舱（FR-1.6），但观察转活跃的自动规则
 *   要到第 8 步才做，所以先给用户一个手动选择，避免新线永远看不见。
 */

import { common } from '@kit.AbilityKit';
import { Goal, GoalType, GoalStatus } from '../model/Goal';
import { dateToTimestamp } from '../model/DateUtil';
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
  startActive: boolean;   // true = 直接活跃（进驾驶舱）；false = 先进观察期
}

export class AddGoalViewModel {
  /** 已有战线：页面顶部展示，也让容量校验拿到当前负载 */
  goals: Goal[] = [];

  /** 周预算：从领域常量取，P8 设置页做完后改为可配置 */
  readonly budgetHours: number = DEFAULT_WEEKLY_BUDGET_HOURS;

  private repository: LongArcRepository = new LongArcRepository();

  /** 异步加载已有战线（打开库 + 迁移 + 读取） */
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
   * 三个设计要点：
   * 1. 默认状态 OBSERVATION（FR-1.6）——只记录、不进驾驶舱、不强提醒；
   *    用户勾选"立即进入驾驶舱"时才直接 ACTIVE。
   * 2. priority 取"现有最大 +1"，保证新线排在后面：容量不够时先降新线，不动老节奏。
   * 3. goalId 用时间戳生成，保证唯一且稳定（换设备同步时不冲突）。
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
    const status: GoalStatus = input.startActive ? GoalStatus.ACTIVE : GoalStatus.OBSERVATION;

    const goal: Goal = {
      goalId: goalId,
      name: input.name.trim(),
      type: input.type,
      status: status,
      weeklyBudgetHours: input.weeklyHours,
      dailyMinMinutes: input.dailyMinutes,
      baseAction: input.action.trim(),
      deadline: dateToTimestamp(input.deadline.trim()),
      priority: this.nextPriority(),
      weeklyFrequency: 7,
      streak: 0,
      lastCompletedDate: '',
      updatedAt: now
    };

    await this.repository.saveGoal(goal);
    this.goals = await this.repository.loadGoals();

    return {
      success: true,
      message: status === GoalStatus.ACTIVE
        ? '已加入今日驾驶舱，明天起自动排程'
        : '已加入观察期，可在下周启用'
    };
  }

  /** 新线优先级排在现有战线之后（1 最高） */
  private nextPriority(): number {
    let max: number = 0;
    for (const goal of this.goals) {
      if (goal.priority > max) {
        max = goal.priority;
      }
    }
    return max + 1;
  }
}
