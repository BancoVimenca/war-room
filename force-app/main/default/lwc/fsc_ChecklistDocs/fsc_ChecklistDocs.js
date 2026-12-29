import { LightningElement, api, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import { refreshApex } from '@salesforce/apex';
import { RefreshEvent, registerRefreshHandler, unregisterRefreshHandler } from 'lightning/refresh';
import LightningConfirm from 'lightning/confirm';
import getDocumentacionContratosContext from '@salesforce/apex/FSC_RlaAccionesController.getDocumentacionContratosContext';
import getParallelFlowContext from '@salesforce/apex/FSC_RlaAccionesController.getParallelFlowContext';

import TIENE_PERMISO_ADMINISTRADOR from '@salesforce/customPermission/FSC_CP_Administrador';
import TIENE_PERMISO_ANALISTA_CREDITO from '@salesforce/customPermission/FSC_CP_Analista_Credito';
import TIENE_PERMISO_OFICIAL_NEGOCIO from '@salesforce/customPermission/FSC_CP_Oficial_Negocio';
import TIENE_PERMISO_CONTROL_DOCUMENTOS from '@salesforce/customPermission/FSC_CP_Recepcion_Control_Documentos';
import TIENE_PERMISO_BANCA_SEGURO from '@salesforce/customPermission/FSC_CP_BancaSeguro';
import TIENE_PERMISO_PAGARES from '@salesforce/customPermission/FSC_CP_Generacion_Pagares_Contratos';

import initAndGetRows from '@salesforce/apex/FSC_ChecklistDocsController.initAndGetRows';
import saveRowsWithRequerimiento from '@salesforce/apex/FSC_ChecklistDocsController.saveRowsWithRequerimiento';
import processUploadedFiles from '@salesforce/apex/FSC_ChecklistDocsController.processUploadedFiles';
import deleteUploadedFile from '@salesforce/apex/FSC_ChecklistDocsController.deleteUploadedFile';

import SUBESTADO_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_Subestado__c';

const SUBESTADO_ANALISIS = 'Recepción de documentos – Análisis';
const SUBESTADO_CREDITO = 'Análisis de crédito';
const SUBESTADO_INDICACION_LEGAL = 'Indicación documental Legal';
const SUBESTADO_DESEMBOLSO = 'Documentación para desembolso y firmas';
const SUBESTADO_CONTRATOS = 'Documentación para contratos';
const SUBESTADO_PAGARES = 'Generación de pagarés y plantillas';
const SUBESTADO_GESTIONAR_FIRMAS = 'Gestionar firmas';
const SUBESTADO_VALIDACION_POST_FIRMAS = 'Validación Legal Post-Firmas';

const CAT_ANALISIS = 'Documentos para análisis';
const CAT_BANCA_SEGURO = 'Documentos de Banca Seguro';
const CAT_CONTRATO = 'Documentos para confección de contrato';
const CAT_DESEMBOLSO = 'Documentos para desembolso';

const REQ_OBLIGATORIO = 'Obligatorio';
const REQ_OPCIONAL = 'Opcional';
const REQ_NO_APLICA = 'No aplica';

const ESTADO_PENDIENTE = 'Pendiente';
const ESTADO_APROBADO = 'Aprobado';
const ESTADO_OBSERVADO = 'Observado';

const ACCEPTED_FILE_FORMATS = ['.pdf', '.jpg', '.jpeg', '.png', '.gif', '.bmp', '.tif', '.tiff', '.webp', '.heic', '.doc', '.docx'];

export default class Fsc_ChecklistDocs extends LightningElement {
	@api recordId;

	@track rows = [];
	loading = false;
	errorMessage = null;
	isMultiple = true;
	activeSectionName = '';

	// joinId -> { joinId, noAplica?, comentario?, comentarioOficial?, estadoRevision? }
	pending = new Map();
	pendingCount = 0;

	subestado;
	wiredContratosResult;
	parallelContext = {};
	refreshHandlerId;

	@wire(getDocumentacionContratosContext, { residentialLoanApplicationId: '$recordId' })
	wiredContratos(result) {
		this.wiredContratosResult = result;
		this.rows = this.decorateRows(this.rows);
	}

	get esEtapaContratos() {
		return (
			this.subestado === SUBESTADO_INDICACION_LEGAL ||
			this.subestado === SUBESTADO_CONTRATOS ||
			this.subestado === SUBESTADO_PAGARES
		);
	}

	get esIndicacionLegal() {
		return this.subestado === SUBESTADO_INDICACION_LEGAL;
	}

	get esGestionarFirmas() {
		return this.subestado === SUBESTADO_GESTIONAR_FIRMAS;
	}

	get esValidacionPostFirmas() {
		return this.subestado === SUBESTADO_VALIDACION_POST_FIRMAS;
	}

	get esLegalAsignado() {
		return (
			this.hasAdminPermission ||
			this.parallelContext?.esLegalAsignado === true ||
			this.puedeRevisarContratos ||
			Boolean(TIENE_PERMISO_PAGARES)
		);
	}

	get esBancaSeguroActor() {
		return this.hasAdminPermission || Boolean(TIENE_PERMISO_BANCA_SEGURO) || this.parallelContext?.esBancaSeguroAsignado === true;
	}

	get esOficialActor() {
		return this.hasAdminPermission || this.parallelContext?.esOficial === true || this.hasOfficialPermission;
	}

	get puedeCargarContratos() {
		return this.wiredContratosResult?.data?.puedeCargar === true;
	}

	get puedeRevisarContratos() {
		return this.wiredContratosResult?.data?.puedeRevisar === true || this.parallelContext?.esLegalAsignado === true;
	}

	requerimientoLegalOptions = [
		{ label: 'Obligatorio', value: REQ_OBLIGATORIO },
		{ label: 'Opcional', value: REQ_OPCIONAL },
		{ label: 'No aplica', value: REQ_NO_APLICA },
	];

	estadoRevisionOptions = [
		{ label: 'Pendiente', value: ESTADO_PENDIENTE },
		{ label: 'Aprobado', value: ESTADO_APROBADO },
		{ label: 'Observado', value: ESTADO_OBSERVADO },
	];

	@wire(getRecord, { recordId: '$recordId', fields: [SUBESTADO_FIELD] })
	wiredRla({ data, error }) {
		if (data) {
			const anterior = this.subestado;
			this.subestado = getFieldValue(data, SUBESTADO_FIELD);
			if (anterior && anterior !== this.subestado) {
				this.pending.clear();
				this.pendingCount = 0;
				this.load();
			}
		} else if (error) {
			this.subestado = null;
		}

		if (this.rows?.length) {
			this.rows = this.decorateRows(this.rows);
		}
	}

	connectedCallback() {
		this.refreshHandlerId = registerRefreshHandler(this, this.handleRefreshDocumentacion.bind(this));
		this.load();
	}

	renderedCallback() {
		// LWC no enlaza "value" en un textarea nativo: se sincroniza a mano con el estado de la fila.
		const rowsByJoinId = new Map((this.rows || []).map((r) => [r.joinId, r]));
		this.template.querySelectorAll('textarea[data-field]').forEach((textarea) => {
			const row = rowsByJoinId.get(textarea.dataset.joinid);
			const expectedValue = (row && row[textarea.dataset.field]) || '';
			if (textarea.value !== expectedValue) {
				textarea.value = expectedValue;
			}
		});
	}

	disconnectedCallback() {
		unregisterRefreshHandler(this.refreshHandlerId);
	}

	async handleRefreshDocumentacion() {
		if (this.wiredContratosResult) await refreshApex(this.wiredContratosResult);
		await this.load({ preservePending: true });
		return true;
	}

	get hasReviewerPermission() {
		return Boolean(TIENE_PERMISO_CONTROL_DOCUMENTOS || TIENE_PERMISO_ANALISTA_CREDITO);
	}

	get hasOfficialPermission() {
		return Boolean(TIENE_PERMISO_OFICIAL_NEGOCIO);
	}

	get hasAdminPermission() {
		return Boolean(TIENE_PERMISO_ADMINISTRADOR);
	}

	get isReviewerOnly() {
		if (this.esIndicacionLegal) return this.esLegalAsignado;
		if (this.esValidacionPostFirmas) return this.esLegalAsignado;
		if (this.esEtapaContratos) return this.subestado === SUBESTADO_PAGARES && this.puedeRevisarContratos;
		return this.hasReviewerPermission;
	}

	get isBusinessOfficialOnly() {
		if (this.esGestionarFirmas) return this.esOficialActor;
		if (this.esEtapaContratos) return this.subestado === SUBESTADO_CONTRATOS && this.puedeCargarContratos;
		return this.hasOfficialPermission && !this.hasReviewerPermission && !this.hasAdminPermission;
	}

	get canSave() {
		if (this.esIndicacionLegal || this.esValidacionPostFirmas) return this.esLegalAsignado;
		if (this.esGestionarFirmas) return this.esOficialActor || this.esBancaSeguroActor;
		if (this.esEtapaContratos) return this.isReviewerOnly || this.isBusinessOfficialOnly || this.esBancaSeguroActor || this.esOficialActor;
		return this.hasAdminPermission || this.isReviewerOnly || this.isBusinessOfficialOnly || this.esBancaSeguroActor;
	}

	get hasRows() {
		return Array.isArray(this.rows) && this.rows.length > 0;
	}

	get acceptedFormats() {
		return ACCEPTED_FILE_FORMATS;
	}

	get isSaveDisabled() {
		return this.loading || !this.canSave;
	}

	get hasPendingChanges() {
		return this.pendingCount > 0;
	}

	get canApproveAll() {
		if (this.esIndicacionLegal || this.esGestionarFirmas) return false;
		if (this.esValidacionPostFirmas) return this.esLegalAsignado && this.getRelevantRows().length > 0;
		if (this.esEtapaContratos) return this.subestado === SUBESTADO_PAGARES && this.puedeRevisarContratos && this.getRelevantRows().length > 0;
		return (this.hasAdminPermission || this.isReviewerOnly) && this.getRelevantRows().length > 0;
	}

	get isApproveAllDisabled() {
		return this.loading || !this.canApproveAll;
	}

	get categoryOrder() {
		return [CAT_ANALISIS, CAT_BANCA_SEGURO, CAT_CONTRATO, CAT_DESEMBOLSO];
	}

	normalizeCategoryLabel(label) {
		const s = (label || '').trim();
		return s ? s : 'Sin categoría';
	}

	categoryKeyFromLabel(label) {
		return this.normalizeCategoryLabel(label)
			.toLowerCase()
			.normalize('NFD')
			.replace(/[\u0300-\u036f]/g, '')
			.replace(/[^a-z0-9]+/g, '_')
			.replace(/^_+|_+$/g, '');
	}

	isRowRelevant(row, forReviewer = false) {
		if (!row) return false;
		const cat = this.normalizeCategoryLabel(row.categoria);
		const sub = (this.subestado || '').trim();

		if (cat === CAT_BANCA_SEGURO) {
			if (forReviewer) {
				return this.esBancaSeguroActor;
			}
			return row.esItemBancaSeguroOficial === true ? this.esOficialActor : this.esBancaSeguroActor;
		}

		if (sub === SUBESTADO_ANALISIS) {
			return cat === CAT_ANALISIS;
		}

		if (sub === SUBESTADO_CREDITO) {
			return forReviewer && cat === CAT_ANALISIS;
		}

		if (sub === SUBESTADO_INDICACION_LEGAL) {
			return forReviewer && cat === CAT_CONTRATO;
		}

		if (sub === SUBESTADO_CONTRATOS) {
			return !forReviewer && cat === CAT_CONTRATO;
		}

		if (sub === SUBESTADO_PAGARES) {
			return forReviewer && cat === CAT_CONTRATO;
		}

		if (sub === SUBESTADO_GESTIONAR_FIRMAS) {
			return !forReviewer && cat === CAT_DESEMBOLSO && row.esDesembolsoLegal === true;
		}

		if (sub === SUBESTADO_VALIDACION_POST_FIRMAS) {
			return forReviewer && cat === CAT_DESEMBOLSO && row.esDesembolsoLegal === true;
		}

		if (sub === SUBESTADO_DESEMBOLSO) {
			return cat === CAT_DESEMBOLSO;
		}

		return false;
	}

	isCategoryRelevant(categoryLabel, forReviewer = false) {
		return this.isRowRelevant({ categoria: categoryLabel, esDesembolsoLegal: true }, forReviewer);
	}

	getRelevantRows() {
		if (this.esValidacionPostFirmas) {
			return (this.rows || []).filter(
				(r) => this.normalizeCategoryLabel(r.categoria) === CAT_DESEMBOLSO && r.esDesembolsoLegal === true
			);
		}
		if (this.subestado === SUBESTADO_PAGARES) {
			return (this.rows || []).filter((r) => this.normalizeCategoryLabel(r.categoria) === CAT_CONTRATO);
		}
		const forReviewer = this.esEtapaContratos ? this.isReviewerOnly : this.hasAdminPermission || this.isReviewerOnly;
		return (this.rows || []).filter(
			(r) => this.normalizeCategoryLabel(r.categoria) !== CAT_BANCA_SEGURO && this.isRowRelevant(r, forReviewer)
		);
	}

	get groupedSections() {
		const map = new Map();

		(this.rows || []).forEach((r) => {
			const label = this.normalizeCategoryLabel(r.categoria);
			if (!map.has(label)) {
				map.set(label, { key: this.categoryKeyFromLabel(label), label, rows: [] });
			}
			map.get(label).rows.push(r);
		});

		const sections = Array.from(map.values());

		const order = this.categoryOrder;
		const rank = (label) => {
			const idx = order.indexOf(label);
			return idx === -1 ? 999 : idx;
		};

		sections.sort((a, b) => {
			const ra = rank(a.label);
			const rb = rank(b.label);
			if (ra !== rb) return ra - rb;
			return (a.label || '').localeCompare(b.label || '', 'es');
		});

		return sections.filter((s) => (s.rows || []).length > 0);
	}

	handleAccordionToggle(event) {
		const open = event.detail.openSections;
		this.activeSectionName = Array.isArray(open) ? (open.length ? open[0] : '') : open || '';
	}

	async load({ preservePending = false } = {}) {
		this.loading = true;
		this.errorMessage = null;
		const pendingBeforeLoad = preservePending ? new Map(this.pending) : new Map();

		try {
			const [data, parallelCtx] = await Promise.all([
				initAndGetRows({ residentialLoanApplicationId: this.recordId }),
				this.recordId ? getParallelFlowContext({ residentialLoanApplicationId: this.recordId }).catch(() => ({})) : Promise.resolve({}),
			]);
			this.parallelContext = parallelCtx || {};
			const rowsWithPendingChanges = (data || []).map((row) => {
				const baseRow = { ...row, originalEstadoRevision: row.estadoRevision };
				const pendingChange = pendingBeforeLoad.get(row.joinId);
				return pendingChange ? { ...baseRow, ...pendingChange } : baseRow;
			});
			this.rows = this.decorateRows(rowsWithPendingChanges);
			if (!preservePending) {
				this.pending.clear();
				this.pendingCount = 0;
			}
		} catch (e) {
			this.rows = [];
			this.errorMessage = this.normalizeError(e);
		} finally {
			this.loading = false;
		}
	}

	decorateRows(data) {
		return (data || []).map((r) => {
			const files = (r.files || []).map((f) => ({
				...f,
				url: `/lightning/r/ContentDocument/${f.contentDocumentId}/view`,
				shortTitle: f.title && f.title.length > 15 ? `${f.title.substring(0, 15)}...` : f.title,
			}));

			const hasFile = files.length >= 1;
			const catNorm = this.normalizeCategoryLabel(r.categoria);
			const isBancaSeguroCat = catNorm === CAT_BANCA_SEGURO;
			const isContratoCat = catNorm === CAT_CONTRATO;
			const isDesembolsoLegalRow = catNorm === CAT_DESEMBOLSO && r.esDesembolsoLegal === true;

			const isReviewerRelevant = this.isRowRelevant(r, true);
			const isOfficialRelevant = this.isRowRelevant(r, false);
			const forReviewer = this.esEtapaContratos ? this.isReviewerOnly : this.hasAdminPermission || this.isReviewerOnly;
			const isRelevant = forReviewer ? isReviewerRelevant : isOfficialRelevant;
			const isPendienteOrObservado = r.estadoRevision === ESTADO_PENDIENTE || r.estadoRevision === ESTADO_OBSERVADO;

			const canOfficialEditDocument = isOfficialRelevant && isPendienteOrObservado;
			const canOfficialEditComment =
				isPendienteOrObservado &&
				(isBancaSeguroCat
					? isOfficialRelevant
					: (!this.esEtapaContratos || isOfficialRelevant) && (!isContratoCat || this.subestado === SUBESTADO_CONTRATOS));

			const canReviewerReviewDocument = isReviewerRelevant;

			const reqValue = r.requerimientoLegal || (r.noAplica === true ? REQ_NO_APLICA : REQ_OBLIGATORIO);
			const requerimientoEditable = this.esIndicacionLegal && isContratoCat && this.esLegalAsignado;

			let uploadDisabled = true;
			let noAplicaDisabled = true;
			let comentarioOficialDisabled = true;
			let comentarioDisabled = true;
			let estadoRevisionDisabled = true;

			if (isBancaSeguroCat) {
				const canEditBsItem = r.esItemBancaSeguroOficial === true ? this.esOficialActor : this.esBancaSeguroActor;
				uploadDisabled = !canEditBsItem || !isPendienteOrObservado || r.noAplica === true;
				noAplicaDisabled = !canEditBsItem || !isPendienteOrObservado;
				comentarioOficialDisabled = !(r.esItemBancaSeguroOficial === true && this.esOficialActor && isPendienteOrObservado);
				comentarioDisabled = !this.esBancaSeguroActor;
				estadoRevisionDisabled = !this.esBancaSeguroActor;
			} else if (this.esIndicacionLegal) {
				uploadDisabled = true;
				noAplicaDisabled = true;
				comentarioOficialDisabled = true;
				comentarioDisabled = !(isContratoCat && this.esLegalAsignado);
				estadoRevisionDisabled = true;
			} else if (this.esGestionarFirmas) {
				const puedeCargarDesembolsoLegal = isDesembolsoLegalRow && this.esOficialActor && isPendienteOrObservado;
				uploadDisabled = !puedeCargarDesembolsoLegal || r.noAplica === true;
				noAplicaDisabled = !puedeCargarDesembolsoLegal;
				comentarioOficialDisabled = !puedeCargarDesembolsoLegal;
				comentarioDisabled = true;
				estadoRevisionDisabled = true;
			} else if (this.esValidacionPostFirmas) {
				const puedeRevisarDesembolsoLegal = isDesembolsoLegalRow && this.esLegalAsignado;
				uploadDisabled = true;
				noAplicaDisabled = true;
				comentarioOficialDisabled = true;
				comentarioDisabled = !puedeRevisarDesembolsoLegal;
				estadoRevisionDisabled = !puedeRevisarDesembolsoLegal;
			} else if (this.esEtapaContratos) {
				const cargar = this.subestado === SUBESTADO_CONTRATOS && this.puedeCargarContratos;
				const revisar = this.subestado === SUBESTADO_PAGARES && this.puedeRevisarContratos;
				uploadDisabled = !cargar || !canOfficialEditDocument || r.noAplica === true;
				noAplicaDisabled = !cargar || !canOfficialEditDocument;
				comentarioOficialDisabled = !cargar || !canOfficialEditComment;
				comentarioDisabled = !revisar || !canReviewerReviewDocument;
				estadoRevisionDisabled = !revisar || !canReviewerReviewDocument;
			} else if (this.hasAdminPermission) {
				uploadDisabled = !canOfficialEditDocument || r.noAplica === true;
				noAplicaDisabled = !canOfficialEditDocument;
				comentarioOficialDisabled = !canOfficialEditComment;
				comentarioDisabled = !canReviewerReviewDocument;
				estadoRevisionDisabled = !canReviewerReviewDocument;
			} else if (this.isReviewerOnly) {
				uploadDisabled = true;
				noAplicaDisabled = true;
				comentarioOficialDisabled = true;
				comentarioDisabled = !canReviewerReviewDocument;
				estadoRevisionDisabled = !canReviewerReviewDocument;
			} else if (this.isBusinessOfficialOnly) {
				uploadDisabled = !canOfficialEditDocument || r.noAplica === true;
				noAplicaDisabled = !canOfficialEditDocument;
				comentarioOficialDisabled = !canOfficialEditComment;
				comentarioDisabled = true;
				estadoRevisionDisabled = true;
			}

			// Se puede eliminar donde se puede cargar, aun con "No aplica" marcado (misma regla que el checkbox).
			// Solo archivos subidos desde la checklist; los precargados no.
			const canDeleteFiles = !noAplicaDisabled || (isBancaSeguroCat && !uploadDisabled);

			let uploadHint = '';

			if (this.esIndicacionLegal && isContratoCat) {
				uploadHint = 'Clasifique el requerimiento (Obligatorio, Opcional o No aplica) y guarde.';
			} else if (isBancaSeguroCat) {
				if (r.esItemBancaSeguroOficial === true) {
					uploadHint = hasFile ? 'Formulario completado cargado por el Oficial.' : 'Cargue aquí el formulario completado de la aseguradora elegida.';
				} else {
					uploadHint = hasFile ? 'Documento de Banca Seguro disponible.' : 'Banca Seguro carga aquí la cotización o el ZIP de formularios.';
				}
			} else if (this.isReviewerOnly) {
				if (!isReviewerRelevant) {
					uploadHint = 'No corresponde validar esta categoría en el subestado actual.';
				} else if (r.noAplica === true) {
					uploadHint = 'Marcado como No aplica.';
				} else if (reqValue === REQ_OPCIONAL && !hasFile) {
					uploadHint = 'Opcional (sin archivo cargado).';
				} else if (hasFile) {
					uploadHint = 'Documento cargado.';
				} else {
					uploadHint = 'Sin archivo cargado.';
				}
			} else {
				if (!isOfficialRelevant) {
					uploadHint = 'No corresponde editar esta categoría en el subestado actual.';
				} else if (!isPendienteOrObservado) {
					uploadHint = 'Solo se puede modificar si el documento está en Pendiente u Observado.';
				} else if (r.noAplica === true) {
					uploadHint = 'No aplica: no se requiere archivo.';
				} else if (reqValue === REQ_OPCIONAL && !hasFile) {
					uploadHint = 'Opcional: puedes cargarlo si aplica.';
				} else if (!hasFile) {
					uploadHint = 'Requerido: carga uno o más archivos.';
				} else {
					uploadHint = 'Puedes agregar más archivos mientras esté en Pendiente u Observado.';
				}
			}

			const requerimientoBadgeClass =
				reqValue === REQ_NO_APLICA
					? 'slds-badge slds-badge_lightest'
					: reqValue === REQ_OPCIONAL
						? 'slds-badge slds-theme_info'
						: 'slds-badge slds-theme_warning';

			return {
				...r,
				files: files.map((f) => ({ ...f, canDelete: canDeleteFiles && f.eliminable === true })),
				hasFile,
				isRelevant,
				requerimientoEditable,
				requerimientoLegalValue: reqValue,
				requerimientoLegalLabel: reqValue,
				requerimientoBadgeClass,
				uploadDisabled,
				noAplicaDisabled,
				comentarioOficialDisabled,
				comentarioDisabled,
				estadoRevisionDisabled,
				uploadHint,
				estadoRevisionValue: r.estadoRevision || '',
			};
		});
	}

	handleRequerimientoLegalChange(event) {
		const joinId = event.target.dataset.joinid;
		const value = event.detail.value;
		const noAplica = value === REQ_NO_APLICA;

		this.upsertPending(joinId, {
			requerimientoLegal: value,
			noAplica,
		});

		this.updateRow(joinId, {
			requerimientoLegal: value,
			noAplica,
		});
	}

	handleNoAplicaChange(event) {
		const joinId = event.target.dataset.joinid;
		const value = event.target.checked;
		const currentRow = (this.rows || []).find((r) => r.joinId === joinId);
		const isContrato = currentRow && this.normalizeCategoryLabel(currentRow.categoria) === CAT_CONTRATO;
		const patch = {
			noAplica: value,
			estadoRevision: ESTADO_PENDIENTE,
			...(isContrato ? { requerimientoLegal: value ? REQ_NO_APLICA : REQ_OBLIGATORIO } : {}),
		};

		this.upsertPending(joinId, patch);
		this.updateRow(joinId, patch);
	}

	handleComentarioChange(event) {
		const joinId = event.target.dataset.joinid;
		const value = event.target.value;

		this.upsertPending(joinId, { comentario: value });
		this.updateRow(joinId, { comentario: value });
	}

	handleComentarioOficialChange(event) {
		const joinId = event.target.dataset.joinid;
		const value = event.target.value;

		this.upsertPending(joinId, {
			comentarioOficial: value,
			estadoRevision: ESTADO_PENDIENTE,
		});

		this.updateRow(joinId, {
			comentarioOficial: value,
			estadoRevision: ESTADO_PENDIENTE,
		});
	}

	handleEstadoRevisionChange(event) {
		const joinId = event.target.dataset.joinid;
		const value = event.detail.value;
		const patch =
			value === ESTADO_PENDIENTE || value === ESTADO_OBSERVADO
				? { estadoRevision: value, noAplica: false }
				: { estadoRevision: value };

		this.upsertPending(joinId, patch);
		this.updateRow(joinId, patch);
	}

	upsertPending(joinId, patch) {
		if (!joinId) return;
		const current = this.pending.get(joinId) || { joinId };
		this.pending.set(joinId, { ...current, ...patch });
		this.pendingCount = this.pending.size;
	}

	updateRow(joinId, patch) {
		const updated = (this.rows || []).map((r) => {
			if (r.joinId !== joinId) return r;
			return { ...r, ...patch };
		});

		this.rows = this.decorateRows(updated);
	}

	validateCategoryComplete(categoryLabel) {
		const cat = this.normalizeCategoryLabel(categoryLabel);
		const inCategory = (this.rows || []).filter((r) => this.normalizeCategoryLabel(r.categoria) === cat);

		if (inCategory.length === 0) return true;

		const invalid = inCategory.filter((r) => {
			if (r.estadoRevision === ESTADO_APROBADO || r.noAplica === true) return false;
			if (cat === CAT_CONTRATO && (r.requerimientoLegal === REQ_OPCIONAL || r.requerimientoLegal === REQ_NO_APLICA)) return false;
			return (r.files || []).length < 1;
		});
		if (invalid.length === 0) return true;

		this.toast(
			'Faltan documentos',
			`Debes cargar todos los documentos obligatorios de la categoría "${cat}" (o marcar "No aplica") antes de guardar.`,
			'warning'
		);
		return false;
	}

	isOnlyBancaSeguroPending() {
		if (this.pending.size === 0) return false;
		const rowsByJoin = new Map((this.rows || []).map((r) => [r.joinId, r]));
		for (const joinId of this.pending.keys()) {
			const row = rowsByJoin.get(joinId);
			if (!row || this.normalizeCategoryLabel(row.categoria) !== CAT_BANCA_SEGURO) {
				return false;
			}
		}
		return true;
	}

	validateRequiredBySubestadoForOfficial() {
		if (this.isOnlyBancaSeguroPending()) {
			return true;
		}
		const sub = (this.subestado || '').trim();

		if (sub === SUBESTADO_ANALISIS) {
			return this.validateCategoryComplete(CAT_ANALISIS);
		}

		if (sub === SUBESTADO_DESEMBOLSO) {
			return this.validateCategoryComplete(CAT_DESEMBOLSO);
		}
		if (sub === SUBESTADO_CONTRATOS) return this.validateCategoryComplete(CAT_CONTRATO);

		return true;
	}

	validateReviewerBySubestado({ allowPendingRows = false } = {}) {
		if (this.isOnlyBancaSeguroPending()) return true;
		if (this.esIndicacionLegal) return true;
		if (!this.isReviewerOnly) return true;
		if (this.subestado === SUBESTADO_PAGARES && !this.validateCategoryComplete(CAT_CONTRATO)) return false;

		const relevantRows = this.getRelevantRows();

		if (!relevantRows.length) return true;

		if (
			!allowPendingRows &&
			this.subestado !== SUBESTADO_CREDITO &&
			this.subestado !== SUBESTADO_DESEMBOLSO &&
			this.subestado !== SUBESTADO_VALIDACION_POST_FIRMAS
		) {
			const invalidEstado = relevantRows.find((r) => {
				const isContratoRow = this.normalizeCategoryLabel(r.categoria) === CAT_CONTRATO;
				const reqVal = r.requerimientoLegal || (r.noAplica === true ? REQ_NO_APLICA : REQ_OBLIGATORIO);
				const hasFiles = (r.files || []).length > 0;
				const isExemptContratoRow =
					this.subestado === SUBESTADO_PAGARES &&
					isContratoRow &&
					(r.noAplica === true || reqVal === REQ_NO_APLICA || (reqVal === REQ_OPCIONAL && !hasFiles));
				if (isExemptContratoRow) {
					return false;
				}
				return !r.estadoRevision || r.estadoRevision === ESTADO_PENDIENTE;
			});

			if (invalidEstado) {
				this.toast(
					'Estado de revisión requerido',
					'Debes completar el estado de revisión de todos los documentos de la categoría correspondiente antes de guardar.',
					'warning'
				);
				return false;
			}
		}

		const invalidComentario = relevantRows.find((r) => r.estadoRevision === ESTADO_OBSERVADO && (!r.comentario || !r.comentario.trim()));

		if (invalidComentario) {
			this.toast('Comentario requerido', 'Si un documento queda con estado "Observado", debes ingresar un comentario.', 'warning');
			return false;
		}

		return true;
	}

	async handleSave() {
		await this.savePendingChanges('Cambios guardados correctamente.');
	}

	async handleApproveAll() {
		if (!this.canApproveAll) {
			return;
		}

		// SOL-0391: Al aprobar masivamente, seleccionar únicamente los documentos que posean al menos un archivo adjunto.
		const relevantRows = this.getRelevantRows();
		const rowsWithAttachment = relevantRows.filter((r) => r.joinId && (r.files || []).length > 0);

		if (!rowsWithAttachment.length) {
			this.toast('Sin archivos adjuntos', 'No hay documentos con archivos adjuntos para aprobar masivamente.', 'warning');
			return;
		}

		const rowsToApprove = rowsWithAttachment.filter((r) => r.estadoRevision !== ESTADO_APROBADO);
		const skippedWithoutAttachment = relevantRows.filter((r) => (r.files || []).length === 0).length;

		if (!rowsToApprove.length) {
			const suffix = skippedWithoutAttachment > 0 ? ` (${skippedWithoutAttachment} sin adjunto no se seleccionaron).` : '.';
			this.toast('Sin cambios', `Todos los documentos con archivo adjunto ya están aprobados${suffix}`, 'info');
			return;
		}

		rowsToApprove.forEach((row) => {
			this.upsertPending(row.joinId, { estadoRevision: ESTADO_APROBADO });
			this.updateRow(row.joinId, { estadoRevision: ESTADO_APROBADO });
		});

		const msg =
			skippedWithoutAttachment > 0
				? `Se aprobaron ${rowsToApprove.length} documento(s) con archivo adjunto. ${skippedWithoutAttachment} documento(s) sin archivo adjunto quedaron sin seleccionar.`
				: `Se aprobaron ${rowsToApprove.length} documento(s) con archivo adjunto.`;

		await this.savePendingChanges(msg, { allowPendingRows: true });
	}

	async savePendingChanges(successMessage, { allowPendingRows = false } = {}) {
		if (this.pending.size === 0) {
			this.toast('Sin cambios', 'No hay cambios para guardar.', 'info');
			return;
		}

		if (
			!this.esIndicacionLegal &&
			!this.esValidacionPostFirmas &&
			(this.hasAdminPermission || this.isBusinessOfficialOnly) &&
			!this.validateRequiredBySubestadoForOfficial()
		) {
			return;
		}

		if (!this.validateReviewerBySubestado({ allowPendingRows })) {
			return;
		}

		this.loading = true;

		try {
			const joinIds = [];
			const noAplicaList = [];
			const requerimientoLegalList = [];
			const comentarioList = [];
			const comentarioOficialList = [];
			const estadoRevisionList = [];

			for (const value of this.pending.values()) {
				joinIds.push(value.joinId);
				noAplicaList.push(Object.prototype.hasOwnProperty.call(value, 'noAplica') ? value.noAplica : null);
				requerimientoLegalList.push(
					Object.prototype.hasOwnProperty.call(value, 'requerimientoLegal') ? value.requerimientoLegal : null
				);
				comentarioList.push(Object.prototype.hasOwnProperty.call(value, 'comentario') ? value.comentario : null);
				comentarioOficialList.push(Object.prototype.hasOwnProperty.call(value, 'comentarioOficial') ? value.comentarioOficial : null);
				estadoRevisionList.push(Object.prototype.hasOwnProperty.call(value, 'estadoRevision') ? value.estadoRevision : null);
			}

			await saveRowsWithRequerimiento({
				joinIds,
				noAplicaList,
				requerimientoLegalList,
				comentarioList,
				comentarioOficialList,
				estadoRevisionList,
			});

			this.toast('Guardado', successMessage, 'success');
			await this.load();
			this.dispatchEvent(new RefreshEvent());
		} catch (e) {
			this.toast('Error', this.normalizeError(e), 'error');
		} finally {
			this.loading = false;
		}
	}

	async handleUploadFinished(event) {
		const joinId = event.currentTarget?.dataset?.joinid;

		const uploaded = event.detail.files || [];
		const contentDocumentIds = uploaded.map((f) => f.documentId).filter(Boolean);

		if (!joinId || contentDocumentIds.length === 0) {
			this.toast('Error', 'No se pudo identificar el join o el archivo.', 'error');
			return;
		}

		this.loading = true;
		try {
			const result = await processUploadedFiles({
				residentialLoanApplicationId: this.recordId,
				joinId,
				contentDocumentIds,
			});

			await this.load({ preservePending: true });
			this.dispatchEvent(new RefreshEvent());

			const rejectedFileNames = result?.rejectedFileNames || [];
			const acceptedCount = (result?.acceptedContentDocumentIds || []).length;
			if (rejectedFileNames.length > 0) {
				const acceptedMessage = acceptedCount > 0 ? ` Se cargaron ${acceptedCount} archivo(s) válido(s).` : '';
				this.toast('Formato no permitido', `No se admitieron: ${rejectedFileNames.join(', ')}.${acceptedMessage}`, 'warning');
			} else {
				this.toast(
					acceptedCount === 1 ? 'Archivo subido' : 'Archivos subidos',
					acceptedCount === 1 ? 'El archivo se cargó correctamente.' : `Se cargaron ${acceptedCount} archivos correctamente.`,
					'success'
				);
			}
		} catch (e) {
			this.toast('Error', this.normalizeError(e), 'error');
			await this.load({ preservePending: true });
		} finally {
			this.loading = false;
		}
	}

	async handleDeleteFile(event) {
		const { joinid: joinId, docid: contentDocumentId, title } = event.currentTarget.dataset;
		if (!joinId || !contentDocumentId) {
			this.toast('Error', 'No se pudo identificar el archivo a eliminar.', 'error');
			return;
		}

		const confirmed = await LightningConfirm.open({
			label: 'Eliminar archivo',
			message: `¿Deseas eliminar el archivo "${title}"? Esta acción no se puede deshacer.`,
			theme: 'warning',
		});
		if (!confirmed) return;

		this.loading = true;
		try {
			await deleteUploadedFile({ joinId, contentDocumentId });
			await this.load({ preservePending: true });
			this.dispatchEvent(new RefreshEvent());
			this.toast('Archivo eliminado', 'El archivo se eliminó correctamente.', 'success');
		} catch (e) {
			this.toast('Error', this.normalizeError(e), 'error');
			await this.load({ preservePending: true });
		} finally {
			this.loading = false;
		}
	}

	toast(title, message, variant) {
		this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
	}

	normalizeError(e) {
		try {
			if (Array.isArray(e?.body)) return e.body.map((x) => x.message).join(' | ');
			if (typeof e?.body?.message === 'string') return e.body.message;
			if (typeof e?.message === 'string') return e.message;
			return 'Error inesperado';
		} catch {
			return 'Error inesperado';
		}
	}
}