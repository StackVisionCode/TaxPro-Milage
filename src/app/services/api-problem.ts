import { HttpErrorResponse } from '@angular/common/http';

/** Datos útiles del ProblemDetails del backend; `params` puede venir arriba o dentro de `extensions`. */
export interface ApiProblem {
  status: number;
  code: string;
  reason: string;
  params: Record<string, unknown>;
}

export function readProblem(error: unknown): ApiProblem | null {
  if (!(error instanceof HttpErrorResponse)) return null;
  let body: unknown = error.error;
  if (typeof body === 'string') {
    try {
      body = JSON.parse(body);
    } catch {
      body = null;
    }
  }
  const problem = (body && typeof body === 'object' ? body : {}) as {
    code?: unknown;
    reason?: unknown;
    params?: unknown;
    extensions?: { code?: unknown; reason?: unknown; params?: unknown };
  };
  const text = (value: unknown) => (typeof value === 'string' ? value.trim() : '');
  const params = problem.params ?? problem.extensions?.params;
  return {
    status: error.status,
    code: text(problem.code ?? problem.extensions?.code),
    reason: text(problem.reason ?? problem.extensions?.reason).toLowerCase(),
    params: params && typeof params === 'object' ? (params as Record<string, unknown>) : {},
  };
}
