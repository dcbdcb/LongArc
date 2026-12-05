/**
 * 日期工具（纯函数，零 @kit 依赖）
 *
 * 为什么单独一个文件：
 * 第 6 步的排程引擎要算「距截止还有几天」「昨天完成了多少」「连续几天未完成」，
 * 这些都需要在 yyyy-MM-dd 之间做加减与比较。之前这些逻辑散在
 * HistoryViewModel.shiftDate、CoachRules.tomorrowString 里，页面和规则各写一份，
 * 一旦有一处写错（比如 12 月 31 日加一天），排查成本很高。
 *
 * 约定：
 * - 日期一律用本地时区的 yyyy-MM-dd 字符串（与数据库、PRD 第 9 节一致）
 * - 时间戳一律用 Unix 毫秒整数（与详细设计第 1 节一致）
 * - 不引入任何平台 API，可以在 Node 下直接跑
 */

/** 两位数补零：7 → "07" */
export function pad2(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

/** 取当天日期字符串 yyyy-MM-dd（本地时区） */
export function todayString(): string {
  const d: Date = new Date();
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
}

/**
 * 把 yyyy-MM-dd 解析成本地零点 Date。
 *
 * 不用 `new Date('2026-12-05')`：那个写法按 UTC 解析，在东八区会变成前一天 08:00，
 * 算「相差几天」时会出现 0.33 天这种小数，四舍五入后错一天。
 * 用 (年, 月-1, 日) 三个数字构造，Date 按本地时区解释，稳定。
 */
function parseDate(date: string): Date {
  const parts: string[] = date.split('-');
  if (parts.length !== 3) {
    return new Date(Number.NaN);
  }
  const y: number = Number.parseInt(parts[0]);
  const m: number = Number.parseInt(parts[1]);
  const d: number = Number.parseInt(parts[2]);
  if (!Number.isFinite(y) || !Number.isFinite(m) || !Number.isFinite(d)) {
    return new Date(Number.NaN);
  }
  return new Date(y, m - 1, d);
}

/** Date → yyyy-MM-dd */
function formatDate(d: Date): string {
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
}

/**
 * 日期加减天数。
 * new Date(y, m-1, d + delta) 会自动处理跨月跨年，不用手写月末判断。
 */
export function shiftDate(date: string, delta: number): string {
  const d: Date = parseDate(date);
  if (Number.isNaN(d.getTime())) {
    return date;
  }
  d.setDate(d.getDate() + delta);
  return formatDate(d);
}

/**
 * from 到 to 相差几天（to 晚于 from 为正）。
 * 解析失败返回 9999 这个"很远"的哨兵值，让调用方走保守分支（当作断签）。
 */
export function daysBetween(from: string, to: string): number {
  const a: Date = parseDate(from);
  const b: Date = parseDate(to);
  if (Number.isNaN(a.getTime()) || Number.isNaN(b.getTime())) {
    return 9999;
  }
  const MS_PER_DAY: number = 24 * 60 * 60 * 1000;
  return Math.round((b.getTime() - a.getTime()) / MS_PER_DAY);
}

/** yyyy-MM-dd → 本地零点时间戳；解析失败返回 0（0 在业务里表示"无截止日"） */
export function dateToTimestamp(date: string): number {
  const d: Date = parseDate(date);
  if (Number.isNaN(d.getTime())) {
    return 0;
  }
  return d.getTime();
}

/** 时间戳 → yyyy-MM-dd（本地时区）；0 返回空串 */
export function timestampToDate(ts: number): string {
  if (!Number.isFinite(ts) || ts <= 0) {
    return '';
  }
  return formatDate(new Date(ts));
}

/** 时间戳 → HH:mm，用于记录列表 */
export function timeLabel(ts: number): string {
  if (!Number.isFinite(ts) || ts <= 0) {
    return '';
  }
  const d: Date = new Date(ts);
  return `${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}
