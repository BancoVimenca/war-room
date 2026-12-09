import { api, LightningElement, wire } from 'lwc';
import { getRecord, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import obtenerContextoRefinanciamiento from '@salesforce/apex/FSC_MontosConsumoService.obtenerContextoRefinanciamiento';
import actualizarRefinanciamiento from '@salesforce/apex/FSC_MontosConsumoService.actualizarRefinanciamiento';

import SUBESTADO_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_Subestado__c';
import STATUS_FIELD from '@salesforce/schema/ResidentialLoanApplication.Status';
import MONTO_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_Monto__c';
import CONSOLIDACION_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_EsConsolidacionDeudas__c';
import REFINANCIAMIENTO_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_EsRefinanciamiento__c';
import MONTO_REFINANCIAR_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_MontoARefinanciar__c';
import MONTO_COMITE_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_MontoComite__c';
import APROBADO_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_CreditoAprobado__c';

const WATCH_FIELDS = [
	SUBESTADO_FIELD,
	STATUS_FIELD,
	MONTO_FIELD,
	CONSOLIDACION_FIELD,
	REFINANCIAMIENTO_FIELD,
	MONTO_REFINANCIAR_FIELD,
	MONTO_COMITE_FIELD,
	APROBADO_FIELD
];

const COLUMNAS = [
	{ label: 'Producto', fieldName: 'producto', type: 'text' },
	{ label: 'N° Cuenta / Tarjeta', fieldName: 'numeroCuenta', type: 'text' },
	{ label: 'Tipo', fieldName: 'lineaProducto', type: 'text' },
	{ label: 'Estado', fieldName: 'estado', type: 'text' },
	{
		label: 'Balance',
		fieldName: 'balance',
		type: 'currency',
		typeAttributes: { currencyCode: 'DOP' }
	}
];

export default class FscRefinanciamientoConsumoRecord extends LightningElement {
	@api recordId;

	columnas = COLUMNAS;
	contexto;
	esConsolidacion = false;
	esRefinanciamiento = false;
	selectedIds = [];
	loading = true;
	saving = false;
	errorMessage;
	_lastSignature;

	@wire(getRecord, { recordId: '$recordId', fields: WATCH_FIELDS })
	wiredRecord({ data }) {
		if (!data || !this.recordId) {
			return;
		}
		const signature = JSON.stringify(
			WATCH_FIELDS.map((field) => data.fields?.[field.fieldApiName]?.value ?? null)
		);
		if (signature !== this._lastSignature) {
			this._lastSignature = signature;
			this.cargarContexto();
		}
	}

	connectedCallback() {
		if (this.recordId) {
			this.cargarContexto();
		}
	}

	async cargarContexto() {
		if (!this.recordId) {
			return;
		}
		this.loading = true;
		this.errorMessage = undefined;
		try {
			const data = await obtenerContextoRefinanciamiento({ solicitudId: this.recordId });
			this.aplicarContexto(data);
		} catch (error) {
			this.errorMessage = this.extraerMensajeError(error);
		} finally {
			this.loading = false;
		}
	}

	aplicarContexto(data) {
		this.contexto = data;
		this.esConsolidacion = Boolean(data?.esConsolidacion);
		this.esRefinanciamiento = Boolean(data?.esRefinanciamiento);
		this.selectedIds = [...(data?.productosSeleccionadosIds || [])];
	}

	get mostrarComponente() {
		return this.contexto?.esConsumo === true;
	}

	get puedeEditar() {
		return this.contexto?.puedeEditar === true;
	}

	get badgeLabel() {
		return this.puedeEditar ? 'Editable (Previo a Análisis)' : 'Solo lectura';
	}

	get badgeClass() {
		return this.puedeEditar ? 'estado-badge estado-badge_editable' : 'estado-badge estado-badge_readonly';
	}

	get deudaConsolidadaBV() {
		return Number(this.contexto?.deudaConsolidadaBV ?? 0);
	}

	get montoSolicitado() {
		return Number(this.contexto?.montoSolicitado ?? 0);
	}

	get productos() {
		return this.contexto?.productos || [];
	}

	get tieneProductos() {
		return this.productos.length > 0;
	}

	get productosSoloLectura() {
		const ids = new Set(this.selectedIds);
		return this.productos.filter((item) => ids.has(item.id));
	}

	get tieneProductosSoloLectura() {
		return this.productosSoloLectura.length > 0;
	}

	get montoRefinanciarPreview() {
		if (!this.esRefinanciamiento) {
			return 0;
		}
		if (!this.puedeEditar && !this.contexto?.seleccionPersistida) {
			return Number(this.contexto?.montoARefinanciar ?? 0);
		}
		const ids = new Set(this.selectedIds);
		const centavos = this.productos.reduce((acum, fila) => {
			return acum + (ids.has(fila.id) ? Math.round(Number(fila.balance ?? 0) * 100) : 0);
		}, 0);
		return centavos / 100;
	}

	// Replica exactamente la Regla 2A de FSC_MontosConsumoService.calcularMontoComite
	get montoComitePreview() {
		const base = this.montoSolicitado;
		if (this.esRefinanciamiento) {
			return this.montoRefinanciarPreview + base;
		}
		if (this.esConsolidacion) {
			return this.deudaConsolidadaBV + base;
		}
		return base;
	}

	get mostrarAlertaSoloConsolidacion() {
		return this.puedeEditar && this.esConsolidacion && !this.esRefinanciamiento && this.deudaConsolidadaBV > 0;
	}

	get mostrarAlertaLegacy() {
		return this.esRefinanciamiento && !this.contexto?.seleccionPersistida && Number(this.contexto?.montoARefinanciar ?? 0) > 0;
	}

	get mostrarAlertaLegacySoloLectura() {
		return !this.puedeEditar && !this.contexto?.seleccionPersistida && Number(this.contexto?.montoARefinanciar ?? 0) > 0;
	}

	get esConsolidacionTexto() {
		return this.esConsolidacion ? 'Sí' : 'No';
	}

	get esRefinanciamientoTexto() {
		return this.esRefinanciamiento ? 'Sí' : 'No';
	}

	get hayCambios() {
		if (!this.contexto || !this.puedeEditar) {
			return false;
		}
		if (this.esConsolidacion !== Boolean(this.contexto.esConsolidacion)) {
			return true;
		}
		if (this.esRefinanciamiento !== Boolean(this.contexto.esRefinanciamiento)) {
			return true;
		}
		if (this.esRefinanciamiento && !this.contexto.seleccionPersistida) {
			return true;
		}
		const actual = [...this.selectedIds].sort().join(',');
		const guardado = [...(this.contexto.productosSeleccionadosIds || [])].sort().join(',');
		return actual !== guardado;
	}

	get disableActions() {
		return this.saving || !this.hayCambios;
	}

	handleConsolidacionChange(event) {
		this.esConsolidacion = event.target.checked;
	}

	handleRefinanciamientoChange(event) {
		this.esRefinanciamiento = event.target.checked;
		if (!this.esRefinanciamiento) {
			this.selectedIds = [];
		}
	}

	handleRowSelection(event) {
		this.selectedIds = (event.detail.selectedRows || []).map((fila) => fila.id);
	}

	handleRestablecer() {
		if (this.contexto) {
			this.aplicarContexto(this.contexto);
		}
	}

	async handleGuardar() {
		this.saving = true;
		this.errorMessage = undefined;
		try {
			const data = await actualizarRefinanciamiento({
				solicitudId: this.recordId,
				esConsolidacion: this.esConsolidacion,
				esRefinanciamiento: this.esRefinanciamiento,
				productosIds: this.esRefinanciamiento ? this.selectedIds : []
			});
			this.aplicarContexto(data);
			await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
			this.dispatchEvent(
				new ShowToastEvent({
					title: 'Refinanciamiento actualizado',
					message: 'Se actualizaron las facilidades seleccionadas y los montos de la solicitud.',
					variant: 'success'
				})
			);
		} catch (error) {
			const message = this.extraerMensajeError(error);
			this.errorMessage = message;
			this.dispatchEvent(
				new ShowToastEvent({
					title: 'No se pudo guardar',
					message,
					variant: 'error'
				})
			);
		} finally {
			this.saving = false;
		}
	}

	extraerMensajeError(error) {
		if (error?.body?.message) {
			return error.body.message;
		}
		if (Array.isArray(error?.body) && error.body.length > 0) {
			return error.body.map((e) => e.message).join(', ');
		}
		return error?.message || 'Ocurrió un error al consultar o actualizar el refinanciamiento.';
	}
}
