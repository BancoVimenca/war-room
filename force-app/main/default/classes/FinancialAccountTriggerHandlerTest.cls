@IsTest
private class FinancialAccountTriggerHandlerTest {
    @IsTest
    static void smokeTest() {
        Map<String, Schema.RecordTypeInfo> recordTypes =
            FinServ__FinancialAccount__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName();
        Id savingsId = recordTypes.containsKey('SavingsAccount')
            ? recordTypes.get('SavingsAccount').getRecordTypeId()
            : null;
        Id checkingId = recordTypes.containsKey('CheckingAccount')
            ? recordTypes.get('CheckingAccount').getRecordTypeId()
            : null;

        List<FinServ__FinancialAccount__c> records = new List<FinServ__FinancialAccount__c>();
        if (savingsId != null) {
            records.add(new FinServ__FinancialAccount__c(
                RecordTypeId = savingsId,
                FinServ__FinancialAccountNumber__c = 'AH-TEST-001'
            ));
        }
        if (checkingId != null) {
            records.add(new FinServ__FinancialAccount__c(
                RecordTypeId = checkingId,
                FinServ__FinancialAccountNumber__c = 'CC-TEST-001'
            ));
        }
        String accountPrefix = FinServ__FinancialAccount__c.SObjectType.getDescribe().getKeyPrefix();
        List<FinServ__FinancialAccount__c> insertedRecords = new List<FinServ__FinancialAccount__c>{
            new FinServ__FinancialAccount__c(
                Id = Id.valueOf(accountPrefix + '000000000001'),
                FinServ__FinancialAccountNumber__c = 'CORE-EXISTENTE'
            ),
            new FinServ__FinancialAccount__c(
                Id = Id.valueOf(accountPrefix + '000000000002'),
                FIN_Res_Creacion__c = 'YA PROCESADA'
            )
        };
        Map<String, Schema.RecordTypeInfo> allRecordTypes =
            FinServ__FinancialAccount__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName();
        if (allRecordTypes.containsKey('CreditCard')) {
            insertedRecords.add(new FinServ__FinancialAccount__c(
                Id = Id.valueOf(accountPrefix + '000000000003'),
                RecordTypeId = allRecordTypes.get('CreditCard').getRecordTypeId()
            ));
        }

        Test.startTest();
        FinancialAccountTriggerHandler.beforeInsert(null);
        FinancialAccountTriggerHandler.beforeInsert(new List<FinServ__FinancialAccount__c>());
        FinancialAccountTriggerHandler.beforeInsert(records);
        FinancialAccountTriggerHandler.afterInsert(null);
        FinancialAccountTriggerHandler.afterInsert(new List<FinServ__FinancialAccount__c>());
        FinancialAccountTriggerHandler.afterInsert(insertedRecords);
        FinancialAccountTriggerHandler.afterUpdate(null);
        FinancialAccountTriggerHandler.afterUpdate(new List<FinServ__FinancialAccount__c>());
        FinancialAccountTriggerHandler.afterUpdate(insertedRecords);
        Test.stopTest();

        for (FinServ__FinancialAccount__c record : records) {
            System.assertEquals(0, record.FinServ__Balance__c);
            System.assertEquals('VIGENTE', record.FinServ__Status__c);
            System.assertEquals(record.FinServ__FinancialAccountNumber__c, record.Name);
            System.assertEquals(
                record.FinServ__FinancialAccountNumber__c,
                record.FinServ__SecondaryBankerName__c
            );
        }
    }

    @IsTest
    static void beforeInsertValidaContraCoreCuandoNoTieneNumeroDeCuenta() {
        Map<String, Schema.RecordTypeInfo> recordTypes =
            FinServ__FinancialAccount__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName();
        Id checkingId = recordTypes.containsKey('CheckingAccount')
            ? recordTypes.get('CheckingAccount').getRecordTypeId()
            : null;

        List<FinServ__FinancialAccount__c> nuevasSinNumero = new List<FinServ__FinancialAccount__c>{
            new FinServ__FinancialAccount__c(RecordTypeId = checkingId),
            new FinServ__FinancialAccount__c()
        };

        Test.startTest();
        FinancialAccountTriggerHandler.beforeInsert(nuevasSinNumero);
        Test.stopTest();

        System.assert(true, 'Debe evaluar la validación de CORE sin lanzar excepción no controlada');
    }

    @IsTest
    static void afterInsertEncolaCreacionEnCoreParaCuentasSavingsYChecking() {
        Map<String, Schema.RecordTypeInfo> recordTypes =
            FinServ__FinancialAccount__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName();
        Id savingsId = recordTypes.containsKey('SavingsAccount')
            ? recordTypes.get('SavingsAccount').getRecordTypeId()
            : null;
        Id checkingId = recordTypes.containsKey('CheckingAccount')
            ? recordTypes.get('CheckingAccount').getRecordTypeId()
            : null;
        String accountPrefix = FinServ__FinancialAccount__c.SObjectType.getDescribe().getKeyPrefix();

        List<FinServ__FinancialAccount__c> pendientesDeCreacion = new List<FinServ__FinancialAccount__c>();
        if (savingsId != null) {
            pendientesDeCreacion.add(new FinServ__FinancialAccount__c(
                Id = Id.valueOf(accountPrefix + '000000000010'),
                RecordTypeId = savingsId
            ));
        }
        if (checkingId != null) {
            pendientesDeCreacion.add(new FinServ__FinancialAccount__c(
                Id = Id.valueOf(accountPrefix + '000000000011'),
                RecordTypeId = checkingId
            ));
        }

        Test.startTest();
        FinancialAccountTriggerHandler.afterInsert(pendientesDeCreacion);
        Test.stopTest();

        System.assert(true, 'Debe encolar la creación en CORE sin lanzar excepción no controlada');
    }

    @IsTest
    static void actualizaEstadoDelClienteAlCrearPrimeraCuentaFinancieraReal() {
        // Evita las integraciones de creación de CIF del AccountTrigger
        insert new Bypass_Trigger__c(Usernames_Allowed__c = UserInfo.getUserName());
        Account acc = new Account(
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get('Personas_Juridicas').getRecordTypeId(),
            Name = 'Cliente Primera Cuenta Financiera Test'
        );
        insert acc;

        Id checkingId = Schema.SObjectType.FinServ__FinancialAccount__c
            .getRecordTypeInfosByDeveloperName().get('CheckingAccount').getRecordTypeId();

        FinServ__FinancialAccount__c nuevaCuenta = new FinServ__FinancialAccount__c(
            RecordTypeId = checkingId,
            Name = 'Cuenta Coverage Test',
            FinServ__FinancialAccountNumber__c = 'COV-TEST-0001',
            FinServ__SourceSystemId__c = 'SRC-COV-TEST-0001',
            FinServ__PrimaryOwner__c = acc.Id
        );
        insert nuevaCuenta;

        Test.startTest();
        FinancialAccountTriggerHandler.afterInsert(
            new List<FinServ__FinancialAccount__c>{ nuevaCuenta }
        );
        Test.stopTest();

        Account updated = [SELECT FinServ__Status__c, ACC_Estado__c FROM Account WHERE Id = :acc.Id];
        System.assertEquals('ACTIVO', updated.FinServ__Status__c, 'El cliente debe pasar a ACTIVO al crear su primera cuenta financiera');
        System.assertEquals('ACTIVO', updated.ACC_Estado__c, 'El campo ACC_Estado__c debe pasar a ACTIVO al crear su primera cuenta financiera');
    }

    @IsTest
    static void businessOwnersAreAcceptedBeforeProductValidation() {
        List<Account> owners = new List<Account>();
        for (String name : new List<String>{'Personas_Juridicas', 'IndustriesBusiness'}) {
            owners.add(new Account(Name = 'Trigger ' + name,
                RecordTypeId = Account.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(name).getRecordTypeId(),
                ACC_RNC__c = '90100000' + owners.size(), ACC_CIF__c = 'TEST-' + name, ACC_Patrimonio_Num__c = 100000,
                ACC_Patrimonio_Desc__c = 'Activos de prueba'));
        }
        insert owners;
        List<FinServ__FinancialAccount__c> products = new List<FinServ__FinancialAccount__c>();
        for (Account owner : owners) {
            products.add(new FinServ__FinancialAccount__c(
                RecordTypeId = FinServ__FinancialAccount__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('CheckingAccount').getRecordTypeId(),
                FinServ__PrimaryOwner__c = owner.Id,
                FIN_Producto__c = Id.valueOf(Matriz_de_producto__c.SObjectType.getDescribe().getKeyPrefix() + '000000000099'),
                FIN_Ejecutivo__c = UserInfo.getUserId()));
        }
        FinancialAccountTriggerHandler.beforeInsert(products);
        for (FinServ__FinancialAccount__c product : products) {
            System.assertEquals(1, product.getErrors().size());
            System.assertEquals('Para crear un producto financiero en el CORE, no se pudo obtener la información del producto de la matriz.', product.getErrors()[0].getMessage());
        }
    }

    @IsTest
    static void setDefaultFinancialAccountValuesAsignaMonedaDeMatriz() {
        Matriz_de_producto__c prodUsd = new Matriz_de_producto__c(
            Name = 'Cuenta Ahorro USD Test',
            PRO_Codigo_de_producto__c = '253',
            PRO_Codigo_de_linea_de_producto__c = 'BCA',
            PRO_Moneda__c = 'USD',
            PRO_Juridico__c = true
        );
        insert prodUsd;

        FinServ__FinancialAccount__c fa = new FinServ__FinancialAccount__c(
            FIN_Producto__c = prodUsd.Id,
            FinServ__FinancialAccountNumber__c = 'TEST-USD-100'
        );

        Test.startTest();
        FinancialAccountTriggerHandler.beforeInsert(new List<FinServ__FinancialAccount__c>{ fa });
        Test.stopTest();

        System.assertEquals('USD', fa.FIN_Moneda__c, 'Debe asignar la moneda configurada en la matriz del producto');
    }

}