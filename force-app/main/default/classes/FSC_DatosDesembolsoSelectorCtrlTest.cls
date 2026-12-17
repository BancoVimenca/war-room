@IsTest
private class FSC_DatosDesembolsoSelectorCtrlTest {
    private static ResidentialLoanApplication createTestRla() {
        Account acc = new Account(Name = 'Cliente Test Desembolso Selector');
        insert acc;

        ResidentialLoanApplication rla = new ResidentialLoanApplication(
            Name = 'Solicitud Test Desembolso',
            AccountId = acc.Id,
            Status = 'En proceso',
            FSC_Subestado__c = 'En Motor Buró'
        );
        insert rla;
        return rla;
    }

    @IsTest
    static void shouldReturnActiveDesembolsoOptions() {
        Test.startTest();
        FSC_DatosDesembolsoSelectorController.OptionsResponse res =
            FSC_DatosDesembolsoSelectorController.getDesembolsoOptions();
        Test.stopTest();

        Assert.isNotNull(res, 'La respuesta de opciones no debe ser nula.');
        Assert.isTrue(res.lineaFinancieraOptions.size() > 0, 'Debe retornar opciones de Línea Financiera.');
        Assert.isTrue(res.productoBancoOptions.size() > 0, 'Debe retornar opciones de Producto Banco.');
        Assert.isTrue(res.subAplicacionOptions.size() > 0, 'Debe retornar opciones de Sub-Aplicación.');
    }

    @IsTest
    static void shouldSaveValidDesembolsoFields() {
        ResidentialLoanApplication rla = createTestRla();
        FSC_DatosDesembolsoSelectorController.OptionsResponse opts =
            FSC_DatosDesembolsoSelectorController.getDesembolsoOptions();

        String lineaVal = opts.lineaFinancieraOptions[0].value;
        String productoVal = opts.productoBancoOptions[0].value;
        String subVal = opts.subAplicacionOptions[0].value;

        Test.startTest();
        FSC_DatosDesembolsoSelectorController.saveDesembolsoFields(
            rla.Id,
            lineaVal,
            productoVal,
            subVal
        );
        Test.stopTest();

        ResidentialLoanApplication updated = [
            SELECT FSC_lineaFinanciera__c, FSC_productoBanco__c, FSC_subAplicacion__c
            FROM ResidentialLoanApplication
            WHERE Id = :rla.Id
        ];
        Assert.areEqual(lineaVal, updated.FSC_lineaFinanciera__c);
        Assert.areEqual(productoVal, updated.FSC_productoBanco__c);
        Assert.areEqual(subVal, updated.FSC_subAplicacion__c);
    }

    @IsTest
    static void shouldClearFieldsWhenNullPassed() {
        ResidentialLoanApplication rla = createTestRla();

        Test.startTest();
        FSC_DatosDesembolsoSelectorController.saveDesembolsoFields(rla.Id, null, '', null);
        Test.stopTest();

        ResidentialLoanApplication updated = [
            SELECT FSC_lineaFinanciera__c, FSC_productoBanco__c, FSC_subAplicacion__c
            FROM ResidentialLoanApplication
            WHERE Id = :rla.Id
        ];
        Assert.isNull(updated.FSC_lineaFinanciera__c);
        Assert.isNull(updated.FSC_productoBanco__c);
        Assert.isNull(updated.FSC_subAplicacion__c);
    }

    @IsTest
    static void shouldRejectInvalidRecordIdOrInvalidOption() {
        ResidentialLoanApplication rla = createTestRla();
        Boolean nullIdThrown = false;
        Boolean invalidOptionThrown = false;

        Test.startTest();
        try {
            FSC_DatosDesembolsoSelectorController.saveDesembolsoFields(null, null, null, null);
        } catch (AuraHandledException e) {
            nullIdThrown = true;
        }

        try {
            FSC_DatosDesembolsoSelectorController.saveDesembolsoFields(
                rla.Id,
                'VALOR_INEXISTENTE_999',
                null,
                null
            );
        } catch (AuraHandledException e) {
            invalidOptionThrown = true;
        }
        Test.stopTest();

        Assert.isTrue(nullIdThrown, 'Debe rechazar un recordId nulo.');
        Assert.isTrue(invalidOptionThrown, 'Debe rechazar valores fuera del catálogo __mdt.');
    }
}
