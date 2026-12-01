import { describe, expect, it } from 'vitest';
import { DUR, EASE } from '../src/ui/motion';

describe('v0.8.4 motion tokens', () => {
  it('uses snappy page / dialog / menu durations', () => {
    expect(DUR.pageEnter).toBe(250);
    expect(DUR.pageExit).toBe(200);
    expect(DUR.dialogEnter).toBe(250);
    expect(DUR.dialogExit).toBe(200);
    expect(DUR.menuEnter).toBe(200);
    expect(DUR.menuExit).toBe(150);
    expect(DUR.pageEnter).toBeLessThan(400);
    expect(DUR.pageExit).toBeLessThan(300);
  });

  it('keeps emphasized easing for continuous motion', () => {
    expect(EASE.decelerate).toBe('cubic-bezier(0.05, 0.7, 0.1, 1)');
    expect(EASE.accelerate).toBe('cubic-bezier(0.3, 0, 0.8, 0.15)');
  });
});
