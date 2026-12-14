import { api, LightningElement } from 'lwc';
import { OmniscriptBaseMixin } from 'omnistudio/omniscriptBaseMixin';
import obtenerProductos from '@salesforce/apex/FSC_MontosConsumoService.obtenerProductos';

const COLUMNAS_REFINANCIAMIENTO = [
	{ label: 'Producto', fieldName: 'producto', type: 'text' },
	{ label: 'N° Cuenta', fieldName: 'numeroCuenta', type: 'text' },
	{ label: 'Tipo', fieldName: 'lineaProducto', type: 'text' },
	{ label: 'Estado', fieldName: 'estado', type: 'text' },
	{ label: 'Moneda', fieldName: 'moneda', type: 'text' },
	{
		label: 'Monto',
		fieldName: 'balance',
		type: 'currency',
		typeAttributes: { currencyCode: 'DOP' }
	}
];

const COLUMNAS_CONSOLIDACION = [
	{ label: 'Entidad', fieldName: 'entidad', type: 'text' },
	{ label: 'Producto', fieldName: 'producto', type: 'text' },
	{ label: 'N° Cuenta / Tipo', fieldName: 'numeroCuenta', type: 'text' },
	{ label: 'Estado', fieldName: 'estado', type: 'text' },
	{ label: 'Moneda', fieldName: 'moneda', type: 'text' },
	{
		label: 'Monto',
		fieldName: 'balance',
		type: 'currency',
		typeAttributes: { currencyCode: 'DOP' }
	}
];

export default class FscRefinanciamientoConsumo extends OmniscriptBaseMixin(LightningElement) {
	columnasRefinanciamiento = COLUMNAS_REFINANCIAMIENTO;
	columnasConsolidacion = COLUMNAS_CONSOLIDACION;

	productosBv = [];
	seleccionRefinanciamiento = [];
	seleccionConsolidacion = [];
	cargando = false;
	error = false;
	_cuentaId;
	_esRefinanciamiento;
	_esConsolidacionDeudas;
	_solicitudProductos;
	_ultimoEstadoFlags;

	@api
	get cuentaId() {
		return this._cuentaId;
	}

	set cuentaId(value) {
		if (value !== this._cuentaId) {
			this._cuentaId = value;
			if (this.isConnected) {
				this.cargarProductos();
			}
		}
	}

	@api
	get esRefinanciamiento() {
		return this._esRefinanciamiento;
	}

	set esRefinanciamiento(value) {
		if (value !== this._esRefinanciamiento) {
			this._esRefinanciamiento = value;
			if (value !== 'Si') {
				this.seleccionRefinanciamiento = [];
			}
			if (this.isConnected) {
				this.guardarSeleccion();
			}
		}
	}

	@api
	get esConsolidacionDeudas() {
		return this._esConsolidacionDeudas;
	}

	set esConsolidacionDeudas(value) {
		if (value !== this._esConsolidacionDeudas) {
			this._esConsolidacionDeudas = value;
			if (value !== 'Si') {
				this.seleccionConsolidacion = [];
			}
			if (this.isConnected) {
				this.guardarSeleccion();
			}
		}
	}

	connectedCallback() {
		this.cargarProductos();
	}

	renderedCallback() {
		const estadoActual = `${this.mostrarRefinanciamiento}|${this.mostrarConsolidacion}`;
		if (this._ultimoEstadoFlags !== undefined && this._ultimoEstadoFlags !== estadoActual) {
			if (!this.mostrarRefinanciamiento) {
				this.seleccionRefinanciamiento = [];
			}
			if (!this.mostrarConsolidacion) {
				this.seleccionConsolidacion = [];
			}
			this.guardarSeleccion();
		}
		this._ultimoEstadoFlags = estadoActual;
	}

	get mostrarRefinanciamiento() {
		const val = this._esRefinanciamiento ?? this.omniJsonData?.DatosGeneralesSolicitud?.FSC_EsRefinanciamiento__c;
		return val === 'Si' || val === true;
	}

	get mostrarConsolidacion() {
		const val = this.omniJsonData?.DatosGeneralesSolicitud?.FSC_EsConsolidacionDeudas__c ?? this._esConsolidacionDeudas;
		return val === 'Si' || val === true;
	}

	get mostrarSeccion() {
		return this.mostrarRefinanciamiento || this.mostrarConsolidacion;
	}

	get prestamosVigentesBv() {
		return this.productosBv.filter((fila) => fila.esPrestamo);
	}

	get tienePrestamosRefinanciamiento() {
		return this.prestamosVigentesBv.length > 0;
	}

	get facilidadesExternasDeudor() {
		const solicitantesRaw = this.omniJsonData?.DatosSolicitante?.LoanApplicant;
		const solicitantes = Array.isArray(solicitantesRaw)
			? solicitantesRaw
			: solicitantesRaw
				? [solicitantesRaw]
				: [];
		const deudor = solicitantes.find((s) => {
			const tipo = String(s?.FSC_TipoSolicitante__c || '').trim().toLowerCase();
			return tipo === 'deudor';
		});
		if (!deudor) {
			return [];
		}
		const raw =
			deudor.FSC_Facilidad_Otra_Institucion__c ||
			deudor.FSC_Facilidad_Otra_Institucion__r ||
			deudor.FSC_Facilidades_Otras_Instituciones__r ||
			[];
		const lista = Array.isArray(raw) ? raw : Array.isArray(raw?.records) ? raw.records : [];
		return lista.map((item, idx) => ({
			rowKey: item.Id ? `extId:${item.Id}` : `ext:${idx}`,
			id: item.Id || null,
			entidad: item.FSC_EntidadFinanciera__c || 'Otra institución',
			producto: item.FSC_Facilidad__c || item.FSC_TipoFacilidad__c || 'Facilidad externa',
			numeroCuenta: item.FSC_TipoFacilidad__c || item.Name || 'Externa',
			tipoFacilidad: item.FSC_TipoFacilidad__c || '',
			facilidad: item.FSC_Facilidad__c || '',
			estado: 'Otra institución',
			moneda: item.FSC_Moneda__c || 'DOP',
			balance: Number(item.FSC_Balance__c ?? 0),
			esExterna: true
		}));
	}

	get productosConsolidacion() {
		return [...this.productosBv, ...this.facilidadesExternasDeudor];
	}

	get tieneProductosConsolidacion() {
		return this.productosConsolidacion.length > 0;
	}

	get montoRefinanciar() {
		if (!this.mostrarRefinanciamiento) {
			return 0;
		}
		const keys = new Set(this.seleccionRefinanciamiento);
		const centavos = this.prestamosVigentesBv.reduce((total, fila) => {
			return total + (keys.has(fila.rowKey) ? Math.round(Number(fila.balance ?? 0) * 100) : 0);
		}, 0);
		return centavos / 100;
	}

	get montoConsolidar() {
		if (!this.mostrarConsolidacion) {
			return 0;
		}
		const keys = new Set(this.seleccionConsolidacion);
		const centavos = this.productosConsolidacion.reduce((total, fila) => {
			return total + (keys.has(fila.rowKey) ? Math.round(Number(fila.balance ?? 0) * 100) : 0);
		}, 0);
		return centavos / 100;
	}

	@api
	checkValidity() {
		return !this.mostrarSeccion || (!this.cargando && !this.error);
	}

	async cargarProductos() {
		this._solicitudProductos = undefined;
		this.productosBv = [];
		this.cargando = false;
		this.error = false;

		if (!this.cuentaId) {
			return;
		}

		this.cargando = true;
		const solicitudProductos = obtenerProductos({ cuentaId: this.cuentaId });
		this._solicitudProductos = solicitudProductos;
		try {
			const filas = await solicitudProductos;
			if (this._solicitudProductos !== solicitudProductos) {
				return;
			}
			this.productosBv = (filas || []).map((f) => {
				const rt = f.RecordType?.DeveloperName || '';
				return {
					rowKey: f.Id,
					id: f.Id,
					entidad: 'Banco Vimenca',
					producto: f.FIN_Producto__r?.Name || f.FIN_Linea_de_producto__c || '',
					numeroCuenta: f.FinServ__FinancialAccountNumber__c || f.Name || '',
					lineaProducto: f.FIN_Linea_de_producto__c || '',
					estado: f.FinServ__Status__c || '',
					moneda: f.FIN_Moneda__c || 'DOP',
					balance: Number(f.FinServ__Balance__c ?? 0),
					esPrestamo: rt === 'LoanAccount',
					esExterna: false
				};
			});
			this.restaurarSeleccionPrevia();
			this.guardarSeleccion();
		} catch {
			if (this._solicitudProductos === solicitudProductos) {
				this.error = true;
			}
		} finally {
			if (this._solicitudProductos === solicitudProductos) {
				this.cargando = false;
			}
		}
	}

	restaurarSeleccionPrevia() {
		const anterior = this.omniJsonData?.RefinanciamientoConsumo;
		if (!anterior || anterior.cuentaId !== this.cuentaId || !anterior.ids) {
			return;
		}
		try {
			const parsed = JSON.parse(anterior.ids);
			const prestamoKeys = new Set(this.prestamosVigentesBv.map((f) => f.rowKey));
			const consKeys = new Set(this.productosConsolidacion.map((f) => f.rowKey));
			if (Array.isArray(parsed)) {
				this.seleccionRefinanciamiento = parsed.filter((id) => prestamoKeys.has(id));
			} else if (parsed && typeof parsed === 'object') {
				this.seleccionRefinanciamiento = (parsed.refinanciamientoIds || []).filter((id) => prestamoKeys.has(id));
				const bvCons = (parsed.consolidacionBvIds || []).filter((id) => consKeys.has(id));
				this.seleccionConsolidacion = [...bvCons];
			}
		} catch {
			// Ignorar JSON previo malformado.
		}
	}

	seleccionarRefinanciamiento(event) {
		this.seleccionRefinanciamiento = (event.detail.selectedRows || []).map((fila) => fila.rowKey);
		this.guardarSeleccion();
	}

	seleccionarConsolidacion(event) {
		this.seleccionConsolidacion = (event.detail.selectedRows || []).map((fila) => fila.rowKey);
		this.guardarSeleccion();
	}

	guardarSeleccion() {
		const refinanciamientoIds = this.mostrarRefinanciamiento ? [...this.seleccionRefinanciamiento] : [];
		const consKeys = new Set(this.mostrarConsolidacion ? this.seleccionConsolidacion : []);
		const consolidacionBvIds = [];
		const consolidacionExternas = [];

		for (const fila of this.productosConsolidacion) {
			if (!consKeys.has(fila.rowKey)) {
				continue;
			}
			if (fila.esExterna) {
				consolidacionExternas.push({
					id: fila.id,
					entidad: fila.entidad,
					tipoFacilidad: fila.tipoFacilidad,
					facilidad: fila.facilidad,
					balance: fila.balance
				});
			} else {
				consolidacionBvIds.push(fila.id);
			}
		}

		// Se envían ambas selecciones independientes para que Apex valide y recalcule en servidor.
		this.omniApplyCallResp({
			RefinanciamientoConsumo: {
				cuentaId: this.cuentaId,
				ids: JSON.stringify({
					refinanciamientoIds,
					consolidacionBvIds,
					consolidacionExternas
				})
			}
		});
	}
}
