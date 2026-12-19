export type Summary = {
  api_url: string;
  total: number;
  models: string[];
  model: string;
  updated: number;
  changed: boolean;
  pending: boolean;
};
export type Status = {
  history?: string[];
  configured: boolean;
  detected: boolean;
  summary: Summary | null;
  warning: string | null;
};
