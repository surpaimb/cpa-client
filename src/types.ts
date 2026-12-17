export type Summary = {
  total: number;
  models: string[];
  model: string;
  updated: number;
  changed: boolean;
  pending: boolean;
};
export type Status = {
  configured: boolean;
  detected: boolean;
  summary: Summary | null;
  warning: string | null;
};
