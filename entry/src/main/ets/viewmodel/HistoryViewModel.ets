/**
 * 历史记录页 ViewModel
 *
 * 对应 PRD P1「查看记录」主操作，以及 FR-12.7「只跟用户自己的历史比」。
 * 职责：
 * - 从仓储读取全部完成记录
 * - 把扁平的任务列表按日期分组，生成页面可直接渲染的结构
 * - 不写 SQL、不碰 UI 组件
 *
 * 第 6 步的变化：
 * - 日期加减与 HH:mm 格式化改用 model/DateUtil，删掉本文件里重复的两个私有方法
 * - 主题色改用 model/Goal.themeColorFor（原来和驾驶舱各写一份）
 * - 记录里带上档位，方便回看"那天是按保底还是冲刺完成的"
 */

import { common } from '@kit.AbilityKit';
import { Goal, DailyTask, taskLevelName, themeColorFor } from '../model/Goal';
import { todayString, shiftDate, timeLabel } from '../model/DateUtil';
import { LongArcRepository } from '../data/LongArcRepository';

/** 一条历史完成记录（页面展示用，已把 goalId 换成可读的战线名） */
export interface HistoryItem {
  taskId: string;
  goalName: string;
  action: string;
  levelLabel: string;
  actualValue: number;
  targetValue: number;
  unit: string;
  timeLabel: string;   // 完成时刻 HH:mm
  themeColor: string;
}

/** 一天的分组 */
export interface HistoryDayGroup {
  date: string;          // yyyy-MM-dd，用作 ForEach 的 key
  label: string;         // 今天 / 昨天 / 12月3日
  count: number;         // 当天完成条数
  items: HistoryItem[];
}

export class HistoryViewModel {
  groups: HistoryDayGroup[] = [];
  totalCount: number = 0;

  private repository: LongArcRepository = new LongArcRepository();
  private goals: Goal[] = [];
  private loaded: boolean = false;

  /** 异步加载：打开库 → 读战线（取名字/颜色）→ 读完成记录 → 分组 */
  async load(context: common.UIAbilityContext): Promise<void> {
    if (this.loaded) {
      return;
    }
    await this.repository.init(context);
    this.goals = await this.repository.loadGoals();
    const tasks: DailyTask[] = await this.repository.loadCompletedTasks();
    this.totalCount = tasks.length;
    this.groups = this.buildGroups(tasks);
    this.loaded = true;
  }

  /**
   * 按日期分组。
   *
   * 仓储已经按 task_date DESC, completed_at DESC 排好序，
   * 所以这里只要顺序遍历：日期变了就新开一组，否则往当前组里加。
   * O(n) 一次扫描完成，不需要先排序。
   */
  private buildGroups(tasks: DailyTask[]): HistoryDayGroup[] {
    const groups: HistoryDayGroup[] = [];
    let currentDate: string = '';
    for (const task of tasks) {
      if (task.date !== currentDate) {
        currentDate = task.date;
        groups.push({
          date: task.date,
          label: this.dayLabel(task.date),
          count: 0,
          items: []
        });
      }
      const group: HistoryDayGroup = groups[groups.length - 1];
      const goal: Goal | undefined = this.findGoal(task.goalId);
      group.items.push({
        taskId: task.taskId,
        goalName: goal === undefined ? '已归档战线' : goal.name,
        action: task.action,
        levelLabel: taskLevelName(task.level),
        actualValue: task.actualValue,
        targetValue: task.targetValue,
        unit: task.unit,
        timeLabel: timeLabel(task.completedAt),
        themeColor: goal === undefined ? '#64748B' : themeColorFor(goal.type)
      });
      group.count++;
    }
    return groups;
  }

  /** 用 goalId 找战线；找不到（已归档/已删除）时调用方给兜底文案 */
  private findGoal(goalId: string): Goal | undefined {
    return this.goals.find((g: Goal) => g.goalId === goalId);
  }

  /** 日期标签：今天 / 昨天 / M月d日 */
  private dayLabel(date: string): string {
    const today: string = todayString();
    if (date === today) {
      return '今天';
    }
    if (date === shiftDate(today, -1)) {
      return '昨天';
    }
    const parts: string[] = date.split('-');
    return `${Number(parts[1])}月${Number(parts[2])}日`;
  }
}
