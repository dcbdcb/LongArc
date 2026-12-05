/**
 * 排程相关的领域类型（纯类型 + 纯函数，零 @kit 依赖）
 *
 * 对应详细设计：
 * - 3.2 DailySignals（排程输入，不落库）
 * - 6.1 ScheduleEngine 的输入输出（DailyPlan）
 *
 * 为什么这些类型不放进 Goal.ets：
 * Goal/DailyTask 是"落库的实体"，ScheduleSignals/DailyPlan 是"一次计算的产物"，
 * 生命周期完全不同。分开文件，将来 ScheduleEngine 整个搬到 common HSP 时，
 * 只搬这两个文件，不用连带把实体定义也搬走。
 */

import { DailyTask } from './Goal';
import { CapacityResult } from './Capacity';

/**
 * 排程信号（详细设计 3.2 DailySignals）
 *
 * 用 -1 表示"未授权/没有数据"，而不是 null：
 * ArkTS 严格模式对 null 联合类型的收窄不如数字哨兵稳（前几步已用同样手法，
 * 例如 lastCompletedDate 用空串表示尚未完成）。
 */
export interface ScheduleSignals {
  date: string;
  yesterdayCompletionRate: number;   // 0~1；昨天没有任务时按 1 处理（不惩罚）
  consecutiveMissed: number;         // 连续未完成天数，0 表示昨天全部完成
  energy: number;                    // 1~5，取最近一次闭环；没有记录时为 3
  sleepHours: number;                // -1 = 未授权/无数据
  freeMinutes: number;               // -1 = 未授权/无数据
}

/** 一次排程的产物（详细设计 6.1 的 DailyPlan） */
export interface DailyPlan {
  date: string;
  tasks: DailyTask[];                // 每条活跃战线一条任务
  capacity: CapacityResult;          // 周负荷校验结果，供页面提示
  note: string;                      // 需要提醒用户的一句话（空串表示无）
}

/** 空信号：给"还没有任何历史"的第一天用 */
export function emptySignals(date: string): ScheduleSignals {
  return {
    date: date,
    yesterdayCompletionRate: 1,
    consecutiveMissed: 0,
    energy: 3,
    sleepHours: -1,
    freeMinutes: -1
  };
}
