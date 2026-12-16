@IsTest
private class FSC_LineaFinancieraCommitteeTest {
    private static ResidentialLoanApplication legacyLoan() {
        return new ResidentialLoanApplication(
            Id = '0cd000000000001',
            Status = 'En proceso',
            FSC_Subestado__c = 'Análisis de crédito',
            FSC_InstanciaAprobacion__c = 'Analista',
            FSC_lineaFinanciera__c = 'PAGA TODO',
            FSC_Moneda__c = '1',
            FSC_Monto__c = 150000,
            FSC_DeudaConsolidadaBV__c = 50000,
            FSC_MontoARefinanciar__c = 0,
            FSC_EsConsolidacionDeudas__c = false,
            FSC_EsRefinanciamiento__c = false,
            FSC_MontoComite__c = null
        );
    }

    private static void recalculate(ResidentialLoanApplication original, ResidentialLoanApplication changed) {
        FSC_RLATriggerHandler.recalculateCommitteeAmount(
            new List<ResidentialLoanApplication>{ changed },
            new Map<Id, ResidentialLoanApplication>{ original.Id => original }
        );
    }

    @IsTest
    static void catalogCorrectionPreservesNullAndApproval() {
        ResidentialLoanApplication original = legacyLoan();
        ResidentialLoanApplication changed = original.clone(true, true, false, false);
        changed.FSC_lineaFinanciera__c = '73 - EMPLEADOS TODOPAGO';
        Test.startTest();
        recalculate(original, changed);
        FSC_InstanciasCreditoService.completarAprobacion(
            new List<ResidentialLoanApplication>{ changed },
            new Map<Id, ResidentialLoanApplication>{ original.Id => original }
        );
        Test.stopTest();
        System.assertEquals(null, changed.FSC_MontoComite__c, 'Homologar no debe completar el monto histórico');
        System.assertEquals(false, changed.hasErrors(), 'No debe bloquear la homologación como un cambio financiero');
        System.assertEquals(original.FSC_InstanciaAprobacion__c, changed.FSC_InstanciaAprobacion__c);
        System.assertEquals(original.FSC_Monto__c, changed.FSC_Monto__c);
    }

    @IsTest
    static void clearingCommitteeAlongsideCatalogKeepsBackfill() {
        ResidentialLoanApplication original = legacyLoan();
        original.FSC_MontoComite__c = 200000;
        ResidentialLoanApplication changed = original.clone(true, true, false, false);
        changed.FSC_lineaFinanciera__c = '73 - EMPLEADOS TODOPAGO';
        changed.FSC_MontoComite__c = null;
        recalculate(original, changed);
        System.assertEquals(200000, changed.FSC_MontoComite__c,
            'Borrar un monto existente no debe confundirse con homologar únicamente el catálogo');
    }

    @IsTest
    static void amountChangeStillRecalculatesAndIsBlockedDuringAnalysis() {
        ResidentialLoanApplication original = legacyLoan();
        ResidentialLoanApplication changed = original.clone(true, true, false, false);
        changed.FSC_lineaFinanciera__c = '73 - EMPLEADOS TODOPAGO';
        changed.FSC_Monto__c = 180000;
        recalculate(original, changed);
        FSC_InstanciasCreditoService.completarAprobacion(
            new List<ResidentialLoanApplication>{ changed },
            new Map<Id, ResidentialLoanApplication>{ original.Id => original }
        );
        System.assertEquals(230000, changed.FSC_MontoComite__c);
        System.assertEquals(true, changed.hasErrors(), 'Cambiar el catálogo no debe eludir el bloqueo financiero');
        System.assert(changed.getErrors()[0].getMessage().contains('Devuelva la solicitud a Negocio'));
    }

    @IsTest
    static void everyFinancialInputStillTriggersRecalculation() {
        List<String> fields = new List<String>{ 'FSC_EsConsolidacionDeudas__c', 'FSC_EsRefinanciamiento__c',
            'FSC_DeudaConsolidadaBV__c', 'FSC_MontoARefinanciar__c', 'FSC_Monto__c' };
        List<Object> values = new List<Object>{ true, true, Decimal.valueOf('80000'), Decimal.valueOf('30000'), Decimal.valueOf('180000') };
        for (Integer i = 0; i < fields.size(); i++) {
            ResidentialLoanApplication original = legacyLoan();
            ResidentialLoanApplication changed = original.clone(true, true, false, false);
            changed.FSC_lineaFinanciera__c = '73 - EMPLEADOS TODOPAGO';
            changed.put(fields[i], values[i]);
            recalculate(original, changed);
            System.assertEquals(changed.FSC_Monto__c + changed.FSC_DeudaConsolidadaBV__c,
                changed.FSC_MontoComite__c, 'Debe recalcular al cambiar ' + fields[i]);
        }
    }

    @IsTest
    static void draftSubmissionAndInsertStillCalculate() {
        ResidentialLoanApplication original = legacyLoan();
        original.Status = 'Borrador';
        ResidentialLoanApplication submitted = original.clone(true, true, false, false);
        submitted.Status = 'En proceso';
        submitted.FSC_lineaFinanciera__c = '73 - EMPLEADOS TODOPAGO';
        recalculate(original, submitted);
        System.assertEquals(200000, submitted.FSC_MontoComite__c);
        ResidentialLoanApplication inserted = legacyLoan();
        FSC_RLATriggerHandler.recalculateCommitteeAmount(new List<ResidentialLoanApplication>{ inserted }, null);
        System.assertEquals(200000, inserted.FSC_MontoComite__c);
        ResidentialLoanApplication unchangedDraft = original.clone(true, true, false, false);
        recalculate(original, unchangedDraft);
        System.assertEquals(null, unchangedDraft.FSC_MontoComite__c, 'Un borrador no debe ser calculado');
    }

    @IsTest
    static void otherEditsRetainLegacyBackfill() {
        ResidentialLoanApplication original = legacyLoan();
        ResidentialLoanApplication changed = original.clone(true, true, false, false);
        changed.Name = 'Otro ajuste';
        recalculate(original, changed);
        System.assertEquals(200000, changed.FSC_MontoComite__c, 'Se conserva el comportamiento previo para otros cambios');
        for (String field : new List<String>{ 'Status', 'FSC_Subestado__c', 'FSC_Moneda__c' }) {
            changed = original.clone(true, true, false, false);
            changed.FSC_lineaFinanciera__c = '73 - EMPLEADOS TODOPAGO';
            changed.put(field, field == 'Status' ? 'Cerrada Perdida' : (field == 'FSC_Moneda__c' ? '2' : 'Negocio'));
            recalculate(original, changed);
            System.assertEquals(200000, changed.FSC_MontoComite__c, 'Una transición no es solo homologación: ' + field);
        }
    }

    @IsTest
    static void bulkCatalogAndAmountEditsAreIndependent() {
        List<ResidentialLoanApplication> changed = new List<ResidentialLoanApplication>();
        Map<Id, ResidentialLoanApplication> originals = new Map<Id, ResidentialLoanApplication>();
        for (Integer i = 1; i <= 200; i++) {
            ResidentialLoanApplication original = legacyLoan();
            original.Id = Id.valueOf('0cd' + String.valueOf(i).leftPad(12, '0'));
            if (Math.mod(i, 3) == 0) original.FSC_MontoComite__c = 200000;
            originals.put(original.Id, original);
            ResidentialLoanApplication item = original.clone(true, true, false, false);
            item.FSC_lineaFinanciera__c = '73 - EMPLEADOS TODOPAGO';
            if (Math.mod(i, 2) == 0) item.FSC_Monto__c = 180000;
            changed.add(item);
        }
        Test.startTest();
        FSC_RLATriggerHandler.recalculateCommitteeAmount(changed, originals);
        Test.stopTest();
        for (Integer i = 1; i <= 200; i++) {
            System.assertEquals(Math.mod(i, 2) == 0 ? Decimal.valueOf('230000') : originals.get(changed[i - 1].Id).FSC_MontoComite__c,
                changed[i - 1].FSC_MontoComite__c, 'Cada registro debe conservar su cálculo independiente');
        }
    }
}
