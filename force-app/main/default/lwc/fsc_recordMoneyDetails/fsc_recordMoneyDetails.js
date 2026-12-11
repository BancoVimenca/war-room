import FORM_FACTOR from '@salesforce/client/formFactor';
import { api, LightningElement, wire } from 'lwc';
import { getAllUtilityInfo } from 'lightning/platformUtilityBarApi';
import Toast from 'lightning/toast';
import { getLayout } from 'lightning/uiLayoutApi';
import { getObjectInfo } from 'lightning/uiObjectInfoApi';
import { getFieldValue, getRecord } from 'lightning/uiRecordApi';

const LOAN = 'ResidentialLoanApplication';
const APPLICANT = 'LoanApplicant';
const GUARANTEE = 'FSC_Garantia__c';
const INSURANCE = 'FSC_Seguro__c';
const LOAN_CURRENCY = `${LOAN}.FSC_Moneda__c`;
const LOAN_SUBESTADO = `${LOAN}.FSC_Subestado__c`;
const CREDIT_CREATION_SUBESTADO = 'Creación de crédito';
const APPLICANT_SECTION = 'Datos del Solicitante';
const PYME_PRIMARY_SECTION = 'Information';
const DISBURSEMENT_SECTION = 'Datos del desembolso';
const MIRROR_DISBURSEMENT_LEFT = ['FSC_InstanciaAprobacion__c', 'FSC_Plazo_meses__c', 'FSC_TasaInteresAprobada__c'];
const MIRROR_DISBURSEMENT_RIGHT = ['FSC_CodigoAprobacion__c', 'FSC_CuotaAprobada__c'];
const APPLICANT_CURRENCY = `${APPLICANT}.FSC_MonedaSalario__c`;
const GUARANTEE_CURRENCY = `${GUARANTEE}.FSC_MonedaGarantia__c`;
const CERTIFICATE_CURRENCY = `${GUARANTEE}.FSC_Moneda_Certificado_Deposito__c`;
const INSURANCE_LOAN_CURRENCY = `${INSURANCE}.FSC_Residential_Loan_Application__r.FSC_Moneda__c`;
const ORIGINAL_INCOME = new Set(['FSC_SalarioOriginal__c', 'FSC_OtrosIngresosOriginal__c']);
const LOAN_AMOUNTS = new Set(['FSC_Monto__c', 'FSC_MontoAprobado__c']);
const CONTEXT_FIELDS = {
	[LOAN]: [LOAN_CURRENCY, LOAN_SUBESTADO],
	[APPLICANT]: [APPLICANT_CURRENCY],
	[GUARANTEE]: [GUARANTEE_CURRENCY, CERTIFICATE_CURRENCY],
	[INSURANCE]: [INSURANCE_LOAN_CURRENCY]
};
const CURRENCIES = new Map([
	['1', 'RD$'],
	['DOP', 'RD$'],
	['Pesos Dominicanos', 'RD$'],
	['2', 'US$'],
	['USD', 'US$'],
	['Dólares estadounidenses', 'US$'],
	['3', 'EUR'],
	['EUR', 'EUR']
]);

export default class FscRecordMoneyDetails extends LightningElement {
	@api recordId;
	@api objectApiName;

	editFields = [];
	editRecordId;
	pendingFocus;
	saving = false;
	guaranteeFrameVersion = 0;
	hasUtilityBar = FORM_FACTOR === 'Large';

	@wire(getObjectInfo, { objectApiName: '$objectApiName' })
	objectInfo;

	@wire(getRecord, { recordId: '$recordId', layoutTypes: ['Full'], modes: ['View'], optionalFields: '$contextFields' })
	record;

	@wire(getLayout, { objectApiName: '$objectApiName', layoutType: 'Full', mode: 'View', recordTypeId: '$recordTypeId' })
	layout;

	get contextFields() {
		return CONTEXT_FIELDS[this.objectApiName] || [];
	}

	get recordTypeId() {
		return this.record?.data?.recordTypeId || this.objectInfo?.data?.defaultRecordTypeId;
	}

	get hasError() {
		return Boolean(this.record?.error || this.layout?.error || this.objectInfo?.error);
	}

	get ready() {
		return Boolean(this.record?.data && this.layout?.data && this.objectInfo?.data);
	}

	get editing() {
		return this.editRecordId === this.recordId && this.editFields.length > 0;
	}

	get editFooterClass() {
		return this.hasUtilityBar ? 'edit-footer edit-footer_with-utility' : 'edit-footer';
	}

	async connectedCallback() {
		if (FORM_FACTOR === 'Large') {
			try {
				this.hasUtilityBar = (await getAllUtilityInfo()).length > 0;
			} catch {
				// Conserva el espacio de la barra si Lightning todavía no puede consultarla.
				this.hasUtilityBar = true;
			}
		}
	}

	get sections() {
		if (!this.ready) {
			return [];
		}
		const isCreditCreation = this.objectApiName === LOAN &&
			getFieldValue(this.record.data, LOAN_SUBESTADO) === CREDIT_CREATION_SUBESTADO;

		const mapped = this.layout.data.sections.map((section, sectionIndex) => {
			const key = section.id || String(sectionIndex);
			const label = section.heading || 'Detalles';
			const rows = section.layoutRows.map((row, rowIndex) => ({
				key: rowIndex,
				cells: row.layoutItems.map((item, columnIndex) => ({
					key: columnIndex,
					fields: (item.layoutComponents || []).flatMap((component) => this.displayComponent(component, section, item, key))
				}))
			}));
			if (this.objectApiName === LOAN && label === DISBURSEMENT_SECTION) {
				const extraLeft = MIRROR_DISBURSEMENT_LEFT
					.filter((f) => this.objectInfo.data.fields[f])
					.map((f, idx) => ({
						key: `mirror-${idx}`,
						cells: [
							{ key: 0, fields: this.buildReadonlyField(f, label, `${key}-mirror`) },
							{ key: 1, fields: MIRROR_DISBURSEMENT_RIGHT[idx] && this.objectInfo.data.fields[MIRROR_DISBURSEMENT_RIGHT[idx]]
								? this.buildReadonlyField(MIRROR_DISBURSEMENT_RIGHT[idx], label, `${key}-mirror`)
								: [] }
						]
					}));
				if (extraLeft.length) {
					rows.splice(Math.min(2, rows.length), 0, ...extraLeft);
				}
			}
			return {
				key,
				label,
				gridClass: section.columns === 1 ? 'detail-grid one-column' : 'detail-grid',
				rows,
				isOpen: true
			};
		}).filter((section) => section.rows.some((row) => row.cells.some((cell) => cell.fields.length)));

		if (!isCreditCreation) {
			return mapped;
		}

		const hasApplicantSection = mapped.some((s) => s.label === APPLICANT_SECTION);
		const primaryLabel = hasApplicantSection ? APPLICANT_SECTION : PYME_PRIMARY_SECTION;
		const priorityOrder = new Map([
			[primaryLabel, 0],
			[DISBURSEMENT_SECTION, 1]
		]);

		return mapped
			.map((section, index) => ({
				section: {
					...section,
					isOpen: priorityOrder.has(section.label)
				},
				priority: priorityOrder.has(section.label) ? priorityOrder.get(section.label) : 2,
				index
			}))
			.sort((a, b) => a.priority - b.priority || a.index - b.index)
			.map(({ section }) => section);
	}

	buildReadonlyField(field, sectionHeading, sectionKey) {
		const fieldInfo = this.objectInfo.data.fields[field];
		if (!fieldInfo) {
			return [];
		}
		const money = fieldInfo.dataType === 'Currency' || field === 'FSC_CuotaAprobada__c';
		const amount = money ? getFieldValue(this.record.data, `${this.objectApiName}.${field}`) : null;
		const currency = money ? this.currencyFor(field, sectionHeading) : null;
		return [{
			key: `${sectionKey}-${field}`,
			apiName: field,
			label: fieldInfo.label,
			money,
			amount,
			hasAmount: amount != null,
			currency,
			editable: false,
			editing: false,
			required: false,
			rowClass: 'field-row',
			editLabel: `Editar ${fieldInfo.label}`,
			amountLabel: null,
			amountStep: null
		}];
	}

	displayComponent(component, section, item, sectionKey = 'sec') {
		if (component.componentType === 'VisualforcePage' && component.apiName === 'FSC_GarantiaImportes' && component.visualforceUrl) {
			const url = new URL(component.visualforceUrl);
			url.searchParams.set('id', this.recordId);
			url.searchParams.set('version', this.guaranteeFrameVersion);
			return [{
				key: `${sectionKey}-${component.apiName}`,
				apiName: component.apiName,
				label: section.heading,
				frame: url.href,
				height: Number.parseInt(component.height, 10) || 128
			}];
		}
		const field = component.apiName;
		const fieldInfo = this.objectInfo.data.fields[field];
		if (component.componentType !== 'Field' || !fieldInfo) {
			return [];
		}
		const money = fieldInfo.dataType === 'Currency' ||
			(this.objectApiName === LOAN && LOAN_AMOUNTS.has(field)) ||
			(this.objectApiName === APPLICANT && ORIGINAL_INCOME.has(field));
		const amount = money ? getFieldValue(this.record.data, `${this.objectApiName}.${field}`) : null;
		const label = component.label || fieldInfo.label;
		const currency = money ? this.currencyFor(field, section.heading) : null;
		const editable = this.objectInfo.data.updateable && item.editableForUpdate && fieldInfo.updateable;
		return [{
			key: `${sectionKey}-${field}`,
			apiName: field,
			label,
			money,
			amount,
			hasAmount: amount != null,
			currency,
			editable,
			editing: editable && this.editing && this.editFields.includes(field),
			required: item.required || fieldInfo.required,
			rowClass: editable ? 'field-row field-row_editable' : 'field-row',
			editLabel: `Editar ${label}`,
			amountLabel: money ? `${label} (${currency})` : null,
			amountStep: money ? 10 ** -(fieldInfo.scale ?? 2) : null
		}];
	}

	startEdit(event) {
		if (this.saving) {
			return;
		}
		const key = event.currentTarget.dataset.field;
		const editable = new Set(
			this.sections.flatMap(({ rows }) => rows)
				.flatMap(({ cells }) => cells)
				.flatMap(({ fields }) => fields)
				.filter((field) => field.editable)
				.map((field) => field.apiName)
		);
		const next = new Set(this.editing ? this.editFields : []);
		let field = key;
		// El selector dependiente necesita su campo controlador en el mismo formulario.
		while (editable.has(field) && !next.has(field)) {
			next.add(field);
			field = this.objectInfo.data.fields[field].controllerName;
		}
		this.editRecordId = this.recordId;
		this.editFields = [...next];
		this.pendingFocus = key;
	}

	renderedCallback() {
		if (this.pendingFocus) {
			const view = this.editing ? 'editor' : 'pencil';
			this.template.querySelector(`[data-${view}="${this.pendingFocus}"]`)?.focus?.();
			this.pendingFocus = null;
		}
	}

	cancelEdit() {
		this.pendingFocus = this.editFields[0];
		this.editFields = [];
		this.editRecordId = null;
	}

	handleSubmit(event) {
		event.preventDefault();
		if (!this.editing || this.saving) {
			return;
		}
		const fields = { ...event.detail.fields };
		for (const input of this.template.querySelectorAll('lightning-input[data-amount-field]')) {
			if (!input.reportValidity()) {
				return;
			}
			fields[input.dataset.amountField] = input.value == null || input.value === '' ? null : Number(input.value);
		}
		// Envía solo cambios para conservar los demás valores del registro.
		const changes = Object.fromEntries(Object.entries(fields).filter(([field, value]) =>
			value !== undefined && (value ?? null) !== (this.record.data.fields[field]?.value ?? null)));
		if (!Object.keys(changes).length) {
			this.cancelEdit();
			return;
		}
		this.saving = true;
		event.currentTarget.submit(changes);
	}

	handleSaveSuccess() {
		this.saving = false;
		this.cancelEdit();
		if (this.objectApiName === GUARANTEE) {
			this.guaranteeFrameVersion++;
		}
		Toast.show({ label: 'Cambios guardados', variant: 'success', mode: 'dismissible' }, this);
	}

	handleSaveError() {
		this.saving = false;
	}

	currencyFor(field, section) {
		const record = this.record.data;
		let currency;
		switch (this.objectApiName) {
			case LOAN:
				if (LOAN_AMOUNTS.has(field) || section === 'Datos del desembolso') {
					currency = getFieldValue(record, LOAN_CURRENCY);
				}
				break;
			case APPLICANT:
				currency = ORIGINAL_INCOME.has(field) ? getFieldValue(record, APPLICANT_CURRENCY) : 'DOP';
				break;
			case GUARANTEE:
				currency = getFieldValue(record, field === 'FSC_Monto_Certificado_Deposito__c' ? CERTIFICATE_CURRENCY : GUARANTEE_CURRENCY);
				break;
			case INSURANCE:
				currency = getFieldValue(record, INSURANCE_LOAN_CURRENCY);
				break;
			default:
				break;
		}
		return CURRENCIES.get(currency) || 'Moneda no informada';
	}
}