import { LightningElement, api, wire, track } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { registerRefreshHandler, unregisterRefreshHandler } from 'lightning/refresh';
import getAuditHistory from '@salesforce/apex/FSC_DevolucionesCreditoAuditController.getAuditHistory';

const PAGE_SIZE = 3;

export default class Fsc_RlaDevolucionesAudit extends LightningElement {
	@api recordId;

	@track items = [];
	@track totalDevoluciones = 0;
	@track ultimaDevolucionFormatted = '';
	@track visibleCount = PAGE_SIZE;
	@track error;

	wiredAuditResult;
	refreshHandlerId;

	connectedCallback() {
		this.refreshHandlerId = registerRefreshHandler(this, this.handleRefresh.bind(this));
	}

	disconnectedCallback() {
		unregisterRefreshHandler(this.refreshHandlerId);
	}

	async handleRefresh() {
		if (this.wiredAuditResult) {
			await refreshApex(this.wiredAuditResult);
		}
		return true;
	}

	@wire(getAuditHistory, { residentialLoanApplicationId: '$recordId' })
	wiredHistory(result) {
		this.wiredAuditResult = result;
		const { data, error } = result;
		if (data) {
			this.totalDevoluciones = data.totalDevoluciones || 0;
			this.ultimaDevolucionFormatted = data.ultimaDevolucionFormatted || '';
			this.items = (data.items || []).map((item) => ({
				...item,
				badgeClass: item.esDevolucion ? 'eventBadge returnBadge' : 'eventBadge resendBadge',
				badgeLabel: item.esDevolucion ? 'Devolución' : 'Reenvío Oficial',
				hasDocumentos: Boolean(item.documentosPendientes && item.documentosPendientes.trim()),
			}));
			this.error = undefined;
			this.visibleCount = PAGE_SIZE;
		} else if (error) {
			this.error = error;
			this.items = [];
			this.totalDevoluciones = 0;
		}
	}

	get title() {
		return `Auditoría de devoluciones (${this.totalDevoluciones})`;
	}

	get hasItems() {
		return this.items.length > 0;
	}

	get visibleItems() {
		return this.items.slice(0, this.visibleCount);
	}

	get showViewMore() {
		return this.items.length > this.visibleCount;
	}

	get showEmpty() {
		return !this.error && !this.hasItems;
	}

	get errorMessage() {
		return this.error?.body?.message || 'No se pudo consultar la auditoría de devoluciones.';
	}

	handleViewMore() {
		this.visibleCount += PAGE_SIZE;
	}
}
