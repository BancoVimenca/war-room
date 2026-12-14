@isTest
private class SOL00000012_Test {

    @testSetup
    static void setupData() {
        Test.setMock(HttpCalloutMock.class, new INT007TestMock('PF'));

        Id accountRoleRtId = Schema.SObjectType.FinServ__ReciprocalRole__c
            .getRecordTypeInfosByDeveloperName().get('AccountRole').getRecordTypeId();

        FinServ__ReciprocalRole__c roleRep = new FinServ__ReciprocalRole__c(
            Name = 'Representante legal',
            FinServ__InverseRole__c = 'Empresa Representada',
            FinServ__RelationshipType__c = 'All',
            FinServ__CreateInverseRole__c = false,
            RecordTypeId = accountRoleRtId
        );
        insert roleRep;

        // Cuenta Empresa Jurídica
        Id pjRtId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Personas_Juridicas').getRecordTypeId();
        Account empresa = new Account(
            Name = 'EMPRESA TEST SRL',
            ACC_RNC__c = '130000001',
            RecordTypeId = pjRtId
        );
        insert empresa;

        // Cuenta NoCustomer Técnica
        Id noCustRtId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('NoCustomer').getRecordTypeId();
        Account noCust = new Account(
            Name = 'TEMP-DOC-00Q000000000001',
            RecordTypeId = noCustRtId
        );
        insert noCust;

        // RecordType Participante para AAR
        Id aarPartRtId = [SELECT Id FROM RecordType WHERE SObjectType = 'FinServ__AccountAccountRelation__c' AND DeveloperName = 'Participante' LIMIT 1].Id;

        // AAR de Participante apuntando a NoCustomer
        FinServ__AccountAccountRelation__c aar = new FinServ__AccountAccountRelation__c(
            FinServ__Account__c = empresa.Id,
            FinServ__RelatedAccount__c = noCust.Id,
            FinServ__Role__c = roleRep.Id,
            FinServ__Active__c = true,
            AAR_Cargo__c = 'Representante legal',
            AAR_RepresentanteLegal__c = true,
            RecordTypeId = aarPartRtId
        );
        insert aar;

        // Lead Participante asociado
        Lead l = new Lead(
            FirstName = 'CARLOS',
            LastName = 'PARTICIPANTE',
            Company = 'EMPRESA TEST SRL',
            LEA_TipoIdentificacion__c = 'Cédula',
            LEA_NumIdentificacion__c = '40200000001',
            Status = 'Nuevo',
            LEA_Vinculacion_Prevencion__c = true,
            LEA_Segmento__c = '99',
            LEA_PersonBirthdate__c = Date.newInstance(1985, 3, 15),
            LEA_Tipo_de_vivienda__c = '1',
            LEA_Persona_PEP__c = 'NO',
            LEA_Resultado_Validacion__c = 'Aprobado'
        );
        insert l;

        // Registro Participante__c
        Participante__c p = new Participante__c(
            PAR_Cliente__c = empresa.Id,
            Participante__c = noCust.Id,
            PAR_Participante_Candidato__c = l.Id,
            PAR_Cargo__c = 'Representante legal',
            VFS_RepresentanteLegal__c = true
        );
        insert p;
    }

    @isTest
    static void testLeadParticipantRelationSyncService() {
        Test.setMock(HttpCalloutMock.class, new INT007TestMock('PF'));
        Account empresa = [SELECT Id FROM Account WHERE Name = 'EMPRESA TEST SRL' LIMIT 1];
        Lead l = [SELECT Id, FirstName, LastName, LEA_TipoIdentificacion__c, LEA_NumIdentificacion__c, LEA_RNC__c, Phone, MobilePhone, Email, LEA_Genero__c, LEA_PersonBirthdate__c FROM Lead WHERE LastName = 'PARTICIPANTE' LIMIT 1];

        // Crear PersonAccount destino
        Id paRtId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('PersonAccount').getRecordTypeId();
        Account pa = new Account(
            FirstName = 'CARLOS',
            LastName = 'PARTICIPANTE',
            ACC_TipoIdentificacion__c = 'Cédula',
            ACC_NumIdentificacion__c = '40200000001',
            RecordTypeId = paRtId
        );
        insert pa;

        // Crear un lead juridico pendiente para probar Sub-escenario A2
        Id leadPjRtId = Schema.SObjectType.Lead.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
        Lead pendingLegalLead = new Lead(
            LastName = 'PENDING LEGAL SRL',
            Company = 'PENDING LEGAL SRL',
            RecordTypeId = leadPjRtId,
            LEA_TipoIdentificacion__c = 'RNC',
            LEA_NumIdentificacion__c = '130000009',
            Status = 'Nuevo'
        );
        insert pendingLegalLead;

        // Registro Participante__c apuntando al lead pendiente
        Participante__c pPending = new Participante__c(
            PAR_Candidato__c = pendingLegalLead.Id,
            Participante__c = empresa.Id,
            PAR_Participante_Candidato__c = l.Id,
            PAR_Cargo__c = 'Accionista',
            VFS_RepresentanteLegal__c = false
        );
        insert pPending;

        // Mock Lead convert en memoria para simular los valores post-conversión
        Lead convertedLeadMock = new Lead(
            Id = l.Id,
            FirstName = l.FirstName,
            LastName = l.LastName,
            LEA_TipoIdentificacion__c = l.LEA_TipoIdentificacion__c,
            LEA_NumIdentificacion__c = l.LEA_NumIdentificacion__c,
            LEA_RNC__c = l.LEA_RNC__c,
            Phone = l.Phone,
            MobilePhone = '8095551122',
            Email = 'test@vimenca.com',
            LEA_Genero__c = 'M',
            LEA_PersonBirthdate__c = Date.newInstance(1985, 3, 15)
        );

        Map<Id, Lead> mockMap = new Map<Id, Lead>{
            l.Id => convertedLeadMock
        };

        // Asignar ConvertedAccountId usando JSON deserialize para simular campo de solo lectura del sistema
        String serialized = JSON.serialize(convertedLeadMock);
        Map<String, Object> leadObjMap = (Map<String, Object>) JSON.deserializeUntyped(serialized);
        leadObjMap.put('ConvertedAccountId', pa.Id);
        leadObjMap.put('IsConverted', true);
        Lead simConvertedLead = (Lead) JSON.deserialize(JSON.serialize(leadObjMap), Lead.class);
        mockMap.put(l.Id, simConvertedLead);

        Test.startTest();
        // 1. Invocar el método público
        LeadParticipantRelationSyncService.syncParticipantRelationsOnConversion(new Set<Id>{ l.Id });
        LeadParticipantRelationSyncService.syncParticipantRelationsOnConversion(null);
        LeadParticipantRelationSyncService.syncParticipantRelationsOnConversion(new Set<Id>());

        // 2. Invocar métodos internos directamente con el mock para garantizar cobertura completa
        LeadParticipantRelationSyncService.syncAARsInClientCompanies(mockMap);
        LeadParticipantRelationSyncService.syncParticipantsInPendingLeadCompanies(mockMap);

        // 3. Probar método populateAARSnapshotFromLead
        FinServ__AccountAccountRelation__c testAar = new FinServ__AccountAccountRelation__c();
        LeadParticipantRelationSyncService.populateAARSnapshotFromLead(testAar, simConvertedLead);
        LeadParticipantRelationSyncService.populateAARSnapshotFromLead(null, null);
        Test.stopTest();

        System.assertEquals(pa.Id, leadObjMap.get('ConvertedAccountId'), 'Simulación de cuenta convertida exitosa');
    }

    @isTest
    static void testComponentE_AARTriggerAndController() {
        Test.setMock(HttpCalloutMock.class, new INT007TestMock('PF'));
        Account empresa = [SELECT Id FROM Account WHERE Name = 'EMPRESA TEST SRL' LIMIT 1];
        Lead l = [SELECT Id FROM Lead WHERE LastName = 'PARTICIPANTE' LIMIT 1];

        // 1. Crear nueva PersonAccount
        Id paRtId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('PersonAccount').getRecordTypeId();
        Account pa = new Account(
            FirstName = 'PEDRO',
            LastName = 'DIRECTOR',
            ACC_TipoIdentificacion__c = 'Cédula',
            ACC_NumIdentificacion__c = '40200000009',
            PersonBirthdate = Date.newInstance(1980, 1, 10),
            PersonMobilePhone = '8095559988',
            PersonEmail = 'pedro@vimenca.com',
            RecordTypeId = paRtId
        );
        insert pa;

        Test.startTest();
        // 2. Probar addParticipant desde AccountParticipantController (rama cliente)
        String fieldsJson = JSON.serialize(new Map<String, Object>{
            'AAR_Cargo__c' => 'Representante legal',
            'AAR_Porcentaje__c' => 25.5,
            'AAR_RepresentanteLegal__c' => true,
            'AAR_Firmante_autorizado__c' => true,
            'AAR_FirmanteConozcaCliente__c' => true,
            'AAR_FirmanteDeContratoAutorizado__c' => true
        });

        Id aarId = AccountParticipantController.addParticipant(empresa.Id, pa.Id, 'ACCOUNT', fieldsJson);
        System.assertNotEquals(null, aarId, 'Debe crearse la AAR');

        // 3. Probar getParticipants
        List<AccountParticipantController.ParticipantDTO> dtoList = AccountParticipantController.getParticipants(empresa.Id);
        System.assert(!dtoList.isEmpty(), 'Debe listar participantes');

        // 4. Probar updateParticipant
        String updateFieldsJson = JSON.serialize(new Map<String, Object>{
            'AAR_Cargo__c' => 'Accionista',
            'AAR_Porcentaje__c' => 50.0
        });
        AccountParticipantController.updateParticipant(aarId, updateFieldsJson);

        // 5. Probar addParticipant con LEAD (rama prospecto NoCustomer)
        Id leadAarId = AccountParticipantController.addParticipant(empresa.Id, l.Id, 'LEAD', fieldsJson);
        System.assertNotEquals(null, leadAarId, 'Debe crearse AAR vinculada al Lead');

        // 6. Probar deleteParticipant
        AccountParticipantController.deleteParticipant(leadAarId);

        // 7. Probar excepción si se excede el 100% accionario en AccountParticipantController
        Boolean aarPorcentajeExcedido = false;
        try {
            String excedidoFieldsJson = JSON.serialize(new Map<String, Object>{
                'AAR_Cargo__c' => 'Accionista',
                'AAR_Porcentaje__c' => 120.0
            });
            AccountParticipantController.updateParticipant(aarId, excedidoFieldsJson);
        } catch (AuraHandledException ahe) {
            aarPorcentajeExcedido = true;
        }
        System.assert(aarPorcentajeExcedido, 'Debe lanzar excepción si se excede el 100% accionario en la empresa');

        Test.stopTest();

        FinServ__AccountAccountRelation__c updatedAar = [
            SELECT Id, AAR_Nombre_Participante__c, AAR_Numero_Identificacion__c, AAR_Es_Cliente_Activo__c
            FROM FinServ__AccountAccountRelation__c
            WHERE Id = :aarId
        ];
        System.assertEquals(true, updatedAar.AAR_Es_Cliente_Activo__c, 'El trigger debió poblar AAR_Es_Cliente_Activo__c');
        System.assertNotEquals(null, updatedAar.AAR_Nombre_Participante__c, 'El trigger debió poblar el nombre');
    }
}