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
import MONTO_CONSOLIDAR_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_MontoAConsolidar__c';
import MONTO_COMITE_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_MontoComite__c';
import APROBADO_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_CreditoAprobado__c';

const WATCH_FIELDS = [
	SUBESTADO_FIELD,
	STATUS_FIELD,
	MONTO_FIELD,
	CONSOLIDACION_FIELD,
	REFINANCIAMIENTO_FIELD,
	MONTO_REFINANCIAR_FIELD,
	MONTO_CONSOLIDAR_FIELD,
	MONTO_COMITE_FIELD,
	APROBADO_FIELD
];

const COLUMNAS_REFINANCIAMIENTO = [
	{ label: 'Producto', fieldName: 'producto', type: 'text' },
	{ label: 'N° Cuenta', fieldName: 'numeroCuenta', type: 'text' },
	{ label: 'Tipo', fieldName: 'lineaProducto', type: 'text' },
	{ label: 'Estado', fieldName: 'estado', type: 'text' },
	{ label: 'Moneda', fieldName: 'moneda', type: 'text' },
	{
		label: 'Balance',
		fieldName: 'balance',
		type: 'currency',
		typeAttributes: { currencyCode: 'DOP' }
	}
];

const COLUMNAS_REFINANCIAMIENTO_SOLO_LECTURA = [
	{ label: 'Marcada', fieldName: 'seleccionada', type: 'boolean', initialWidth: 95 },
	...COLUMNAS_REFINANCIAMIENTO
];

const COLUMNAS_CONSOLIDACION = [
	{ label: 'Entidad', fieldName: 'entidad', type: 'text' },
	{ label: 'Producto', fieldName: 'producto', type: 'text' },
	{ label: 'N° Cuenta / Ref.', fieldName: 'numeroCuenta', type: 'text' },
	{ label: 'Estado', fieldName: 'estado', type: 'text' },
	{ label: 'Moneda', fieldName: 'moneda', type: 'text' },
	{
		label: 'Balance',
		fieldName: 'balance',
		type: 'currency',
		typeAttributes: { currencyCode: 'DOP' }
	}
];

const COLUMNAS_CONSOLIDACION_SOLO_LECTURA = [
	{ label: 'Marcada', fieldName: 'seleccionada', type: 'boolean', initialWidth: 95 },
	...COLUMNAS_CONSOLIDACION
];

export default class FscRefinanciamientoConsumoRecord extends LightningElement {
	@api recordId;

	columnasRefinanciamiento = COLUMNAS_REFINANCIAMIENTO;
	columnasRefinanciamientoSoloLectura = COLUMNAS_REFINANCIAMIENTO_SOLO_LECTURA;
	columnasConsolidacion = COLUMNAS_CONSOLIDACION;
	columnasConsolidacionSoloLectura = COLUMNAS_CONSOLIDACION_SOLO_LECTURA;
	contexto;
	esConsolidacion = false;
	esRefinanciamiento = false;
	selectedRefinanciamientoIds = [];
	selectedConsolidacionIds = [];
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
		this.selectedRefinanciamientoIds = [...(data?.productosSeleccionadosIds || [])];
		this.selectedConsolidacionIds = [...(data?.productosConsolidarIds || [])];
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

	get productosRefinanciamiento() {
		return this.contexto?.productosRefinanciamiento || [];
	}

	get tieneProductosRefinanciamiento() {
		return this.productosRefinanciamiento.length > 0;
	}

	get productosConsolidacion() {
		return this.contexto?.productosConsolidacion || [];
	}

	get tieneProductosConsolidacion() {
		return this.productosConsolidacion.length > 0;
	}

	get productosRefinanciamientoSoloLectura() {
		const ids = new Set(this.selectedRefinanciamientoIds);
		return this.productosRefinanciamiento.map((item) => ({
			...item,
			seleccionada: ids.has(item.id)
		}));
	}

	get tieneProductosRefinanciamientoSoloLectura() {
		return this.productosRefinanciamientoSoloLectura.length > 0;
	}

	get productosConsolidacionSoloLectura() {
		const ids = new Set(this.selectedConsolidacionIds);
		return this.productosConsolidacion.map((item) => ({
			...item,
			seleccionada: ids.has(item.id)
		}));
	}

	get tieneProductosConsolidacionSoloLectura() {
		return this.productosConsolidacionSoloLectura.length > 0;
	}

	get montoRefinanciarPreview() {
		if (!this.esRefinanciamiento) {
			return 0;
		}
		if (!this.puedeEditar && !this.contexto?.seleccionPersistida) {
			return Number(this.contexto?.montoARefinanciar ?? 0);
		}
		const ids = new Set(this.selectedRefinanciamientoIds);
		const centavos = this.productosRefinanciamiento.reduce((acum, fila) => {
			return acum + (ids.has(fila.id) ? Math.round(Number(fila.balance ?? 0) * 100) : 0);
		}, 0);
		return centavos / 100;
	}

	get montoConsolidarPreview() {
		if (!this.esConsolidacion) {
			return 0;
		}
		if (!this.puedeEditar && !this.contexto?.seleccionConsolidacionPersistida) {
			return Number(this.contexto?.montoAConsolidar ?? 0);
		}
		const ids = new Set(this.selectedConsolidacionIds);
		const centavos = this.productosConsolidacion.reduce((acum, fila) => {
			return acum + (ids.has(fila.id) ? Math.round(Number(fila.balance ?? 0) * 100) : 0);
		}, 0);
		return centavos / 100;
	}

	// Nueva definición universal: Monto Comité = siempre Monto Solicitado + Deuda Actual Total en BV.
	get montoComitePreview() {
		return this.montoSolicitado + this.deudaConsolidadaBV;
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
		if (this.esConsolidacion && !this.contexto.seleccionConsolidacionPersistida) {
			return true;
		}
		const refActual = [...this.selectedRefinanciamientoIds].sort().join(',');
		const refGuardado = [...(this.contexto.productosSeleccionadosIds || [])].sort().join(',');
		if (refActual !== refGuardado) {
			return true;
		}
		const consActual = [...this.selectedConsolidacionIds].sort().join(',');
		const consGuardado = [...(this.contexto.productosConsolidarIds || [])].sort().join(',');
		return consActual !== consGuardado;
	}

	get disableActions() {
		return this.saving || !this.hayCambios;
	}

	handleRefinanciamientoChange(event) {
		this.esRefinanciamiento = event.target.checked;
		if (!this.esRefinanciamiento) {
			this.selectedRefinanciamientoIds = [];
		}
	}

	handleConsolidacionChange(event) {
		this.esConsolidacion = event.target.checked;
		if (!this.esConsolidacion) {
			this.selectedConsolidacionIds = [];
		}
	}

	handleRefinanciamientoSelection(event) {
		this.selectedRefinanciamientoIds = (event.detail.selectedRows || []).map((fila) => fila.id);
	}

	handleConsolidacionSelection(event) {
		this.selectedConsolidacionIds = (event.detail.selectedRows || []).map((fila) => fila.id);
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
				productosRefinanciamientoIds: this.esRefinanciamiento ? this.selectedRefinanciamientoIds : [],
				productosConsolidacionIds: this.esConsolidacion ? this.selectedConsolidacionIds : []
			});
			this.aplicarContexto(data);
			await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
			this.dispatchEvent(
				new ShowToastEvent({
					title: 'Facilidades actualizadas',
					message: 'Se guardaron las selecciones de refinanciamiento/consolidación y los montos de la solicitud.',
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
		return error?.message || 'Ocurrió un error al consultar o actualizar las facilidades.';
	}
}
