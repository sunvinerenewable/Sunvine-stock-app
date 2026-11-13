import {
  Brand,
  PanelModel,
  Warehouse,
  Party,
  ScanEventBatchRequest,
  ScanBatchResponse,
} from '@sunvine/shared';

const API_BASE = '/api/v1';

class ApiClient {
  private token: string | null = null;

  constructor() {
    this.token = sessionStorage.getItem('sunvine_auth_token');
  }

  setToken(token: string | null) {
    this.token = token;
    if (token) {
      sessionStorage.setItem('sunvine_auth_token', token);
    } else {
      sessionStorage.removeItem('sunvine_auth_token');
    }
  }

  getToken(): string | null {
    return this.token;
  }

  private async request<T>(endpoint: string, options: RequestInit = {}): Promise<T> {
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      ...(options.headers as Record<string, string> || {}),
    };

    if (this.token) {
      headers['Authorization'] = `Bearer ${this.token}`;
    }

    const res = await fetch(`${API_BASE}${endpoint}`, {
      ...options,
      headers,
    });

    if (!res.ok) {
      const errBody = await res.json().catch(() => ({}));
      throw new Error(errBody.message || `Request failed with status ${res.status}`);
    }

    return res.json();
  }

  async login(identifier: string, password: string) {
    const res = await this.request<{ token: string; user: any }>('/auth/login', {
      method: 'POST',
      body: JSON.stringify({ identifier, password }),
    });
    this.setToken(res.token);
    return res;
  }

  async getMe() {
    return this.request<{ user: any }>('/me');
  }

  async getBrands() {
    return this.request<{ brands: Brand[] }>('/masters/brands');
  }

  async getPanelModels(brandId?: string) {
    const qs = brandId ? `?brandId=${encodeURIComponent(brandId)}` : '';
    return this.request<{ panelModels: PanelModel[] }>(`/masters/panel-models${qs}`);
  }

  async getWarehouses() {
    return this.request<{ warehouses: Warehouse[] }>('/masters/warehouses');
  }

  async getParties(type?: string) {
    const qs = type ? `?type=${encodeURIComponent(type)}` : '';
    return this.request<{ parties: Party[] }>(`/masters/parties${qs}`);
  }

  async getInventorySummary() {
    return this.request<{ summary: Record<string, number> }>('/inventory/summary');
  }

  async syncBatch(batch: ScanEventBatchRequest): Promise<ScanBatchResponse> {
    return this.request<ScanBatchResponse>('/scan-events/batch', {
      method: 'POST',
      body: JSON.stringify(batch),
    });
  }

  async getSyncStatus() {
    return this.request<any>('/sync/status');
  }
}

export const api = new ApiClient();
