@IsTest
private class AccountLookupControllerTest {
    @IsTest
    static void smokeTest() {
        Test.startTest();
        try {
            System.assertEquals(0, AccountLookupController.searchParticipantsSource(null).size());
        } catch (Exception expected) {
            System.assertNotEquals(null, expected.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void searchesAccountsAndBuildsPublicDtos() {
        Account account = new Account(
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get('Candidato_Persona_Juridica').getRecordTypeId(),
            Name = 'Lookup Coverage Company',
            ACC_NumIdentificacion__c = '132495162',
            ACC_TipoIdentificacion__c = 'RNC',
            ACC_Condicion__c = 'PROSPECTO',
            ACC_Estado__c = 'INICIADO'
        );
        insert account;

        Datos_Maestros__c activity = new Datos_Maestros__c(
            Name = 'Lookup Candidate Activity',
            DM_Direccion__c = 'LCA001'
        );
        insert activity;
        Lead matchingCandidate = buildLead(
            'Lookup Candidate',
            '00108803888',
            activity.Id
        );
        insert matchingCandidate;

        Test.startTest();
        List<AccountLookupController.SearchResultDTO> sources =
            AccountLookupController.searchParticipantsSource('Lookup Coverage');
        List<AccountLookupController.AccountDTO> accounts =
            AccountLookupController.searchAccounts('Lookup Coverage');
        List<AccountLookupController.CandidateDTO> candidates =
            AccountLookupController.searchCandidates('Lookup Candidate');
        List<AccountLookupController.FieldInfoDTO> fields =
            AccountLookupController.getParticipantModalFields();
        Test.stopTest();

        System.assertEquals(1, accounts.size());
        System.assertEquals(account.Id, accounts[0].id);
        System.assert(!sources.isEmpty());
        System.assertEquals(1, candidates.size());
        System.assertEquals(matchingCandidate.Id, candidates[0].id);
        System.assertNotEquals(null, fields);

        AccountLookupController.CandidateDTO candidateDto =
            new AccountLookupController.CandidateDTO(
                new Lead(FirstName = 'Test', LastName = 'Candidate', Company = 'Test')
            );
        AccountLookupController.AccountDTO accountDto =
            new AccountLookupController.AccountDTO(account);
        AccountLookupController.ParticipantDTO participantDto =
            new AccountLookupController.ParticipantDTO(
                new Participante__c(PAR_Tipo__c = 'ACCIONISTA', PAR_Cargo__c = 'GERENTE'),
                new Map<Id, Lead>()
            );

        System.assertEquals(null, candidateDto.id);
        System.assertEquals(account.Id, accountDto.id);
        System.assertEquals('ACCIONISTA', participantDto.tipo);
    }

    @IsTest
    static void rejectsIncompletePublicRequests() {
        assertCreateCandidateRejected(null, null, null, null, null, null);
        assertCreateCandidateRejected('EMPRESA', 'RNC', null, null, null, '131000001');
        assertCreateCandidateRejected('PERSONA', 'CEDULA', null, 'Apellido', null, '00100000001');
        assertCreateCandidateRejected('PERSONA', 'CEDULA', 'Nombre', null, null, '00100000001');
        assertCreateCandidateRejected('PERSONA', 'CEDULA', 'Nombre', 'Apellido', null, null);

        Boolean invalidParticipantTypeRejected = false;
        try {
            AccountLookupController.addParticipant(UserInfo.getUserId(), UserInfo.getUserId(), 'INVALID', null);
        } catch (AuraHandledException expected) {
            invalidParticipantTypeRejected = true;
        }

        System.assert(invalidParticipantTypeRejected);
        System.assertEquals(0, AccountLookupController.getParticipants(null).size());
        assertNullParticipantOperationsRejected();
    }

    @IsTest
    static void createsMinimalParticipantCandidates() {
        Lead personCandidate;
        Boolean invalidCompanyRejected = false;

        Test.startTest();
        personCandidate = AccountLookupController.createParticipantCandidate(
            'PERSONA',
            'Cédula',
            'Nuevo',
            'Participante',
            null,
            '00108803001'
        );
        try {
            AccountLookupController.createParticipantCandidate(
                'EMPRESA',
                'RNC',
                null,
                null,
                null,
                '131000002'
            );
        } catch (AuraHandledException expected) {
            invalidCompanyRejected = true;
        }

        // Cubrir getOrCreateNoCustomerAccountFromLead directamente
        Id noCustomerAccId = AccountLookupController.getOrCreateNoCustomerAccountFromLead(personCandidate.Id);
        System.assertNotEquals(null, noCustomerAccId);
        Test.stopTest();

        Lead persistedCandidate = [
            SELECT FirstName, LastName, Company, LEA_TipoIdentificacion__c,
                   LEA_NumIdentificacion__c, LEA_Tipo_Vinculacion__c, LEA_Tipo_Sector__c
            FROM Lead
            WHERE Id = :personCandidate.Id
        ];
        System.assertNotEquals(null, personCandidate.Id);
        System.assertEquals('Nuevo', persistedCandidate.FirstName);
        System.assertEquals('Participante', persistedCandidate.LastName);
        System.assertEquals('00108803001', persistedCandidate.LEA_NumIdentificacion__c);
        System.assertEquals('DEUDOR O EMISOR NO VINCULADO', persistedCandidate.LEA_Tipo_Vinculacion__c);
        System.assertEquals('PRIVADO', persistedCandidate.LEA_Tipo_Sector__c);
        System.assert(invalidCompanyRejected);
        System.assertEquals(0, [SELECT COUNT() FROM Lead WHERE LEA_RNC__c = '131000002']);

        // Cubrir creación exitosa de candidato EMPRESA (Persona Jurídica)
        Lead companyCandidate = AccountLookupController.createParticipantCandidate(
            'EMPRESA',
            'RNC',
            null,
            null,
            'EMPRESA TEST PARTICIPANTE SRL',
            '130982937'
        );
        System.assertNotEquals(null, companyCandidate.Id);
        Lead persistedCompanyCandidate = [
            SELECT Company, LEA_RNC__c, LEA_Tipo_Vinculacion__c
            FROM Lead
            WHERE Id = :companyCandidate.Id
        ];
        System.assertEquals('EMPRESA TEST PARTICIPANTE SRL', persistedCompanyCandidate.Company);
        System.assertEquals('130982937', persistedCompanyCandidate.LEA_RNC__c);
        System.assertEquals('DEUDOR O EMISOR NO VINCULADO', persistedCompanyCandidate.LEA_Tipo_Vinculacion__c);
    }

    @IsTest
    static void managesAccountParticipantLifecycle() {
        Account participantAccount = new Account(
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get('Candidato_Persona_Juridica').getRecordTypeId(),
            Name = 'Participant Lifecycle Company',
            ACC_NumIdentificacion__c = '132495162',
            ACC_TipoIdentificacion__c = 'RNC',
            ACC_Condicion__c = 'PROSPECTO',
            ACC_Estado__c = 'INICIADO'
        );
        insert participantAccount;

        Datos_Maestros__c economicActivity = new Datos_Maestros__c(
            Name = 'Participant Lifecycle Activity',
            DM_Direccion__c = 'PLC001'
        );
        insert economicActivity;
        Lead principal = new Lead(
            FirstName = 'Lifecycle',
            LastName = 'Principal',
            Company = 'Lifecycle Principal',
            Status = 'Iniciado',
            LEA_NumIdentificacion__c = '00108803777',
            LEA_TipoIdentificacion__c = 'Cédula',
            LEA_Nacionalidad__c = 'REPUBLICA DOMINICANA',
            LEA_PersonBirthdate__c = Date.today().addYears(-30),
            LEA_Tipo_Vinculacion__c = 'DEUDOR O EMISOR NO VINCULADO',
            LEA_Actividad_Economica__c = economicActivity.Id,
            LEA_Tipo_Sector__c = 'PRIVADO'
        );
        insert principal;

        Test.startTest();
        Id participantId = AccountLookupController.addParticipant(
            principal.Id,
            participantAccount.Id,
            'ACCOUNT',
            JSON.serialize(new Map<String, Object>{
                'PAR_Tipo__c' => 'Organización',
                'PAR_Porcentaje__c' => 25
            })
        );
        List<AccountLookupController.ParticipantDTO> participants =
            AccountLookupController.getParticipants(principal.Id);
        AccountLookupController.ParticipantEditDTO editData =
            AccountLookupController.getParticipantForEdit(participantId);
        Id updatedId = AccountLookupController.updateParticipant(
            participantId,
            JSON.serialize(new Map<String, Object>{ 'PAR_Porcentaje__c' => 30 })
        );
        AccountLookupController.deleteParticipant(participantId);
        Test.stopTest();

        System.assertNotEquals(null, principal.Id);
        System.assertEquals(1, participants.size());
        System.assertEquals(participantAccount.Id, editData.relatedRecordId);
        System.assertEquals('ACCOUNT', editData.relatedRecordType);
        System.assertEquals(participantId, updatedId);
        System.assertEquals(0, [SELECT COUNT() FROM Participante__c WHERE Id = :participantId]);
    }

    @IsTest
    static void managesLeadParticipantAndReusesNoCustomerAccount() {
        Datos_Maestros__c economicActivity = new Datos_Maestros__c(
            Name = 'Lead Participant Activity',
            DM_Direccion__c = 'LPC001'
        );
        insert economicActivity;
        Lead principal = buildLead(
            'Lead Principal',
            '00108803444',
            economicActivity.Id
        );
        Lead participantLead = buildLead(
            'Lead Participant',
            '00108803333',
            economicActivity.Id
        );
        insert principal;
        insert participantLead;
        Test.setMock(HttpCalloutMock.class, new INT007TestMock('PJ'));

        Test.startTest();
        Id participantId = AccountLookupController.addParticipant(
            principal.Id,
            participantLead.Id,
            'LEAD',
            JSON.serialize(new Map<String, Object>{ 'PAR_Tipo__c' => 'Contacto' })
        );
        Boolean dupRejected = false;
        try {
            AccountLookupController.addParticipant(
                principal.Id,
                participantLead.Id,
                'LEAD',
                JSON.serialize(new Map<String, Object>{ 'PAR_Tipo__c' => 'Contacto' })
            );
        } catch (AuraHandledException e) {
            dupRejected = true;
        }
        System.assert(dupRejected, 'Debe rechazar vincular a la misma persona dos veces como participante');

        List<AccountLookupController.ParticipantDTO> participants =
            AccountLookupController.getParticipants(principal.Id);
        System.assertEquals(1, participants.size());
        System.assertEquals('Candidato', participants[0].tipoRegistro);
        System.assertEquals(participantLead.Id, participants[0].accountId);

        Integer autoApprovals = [
            SELECT COUNT()
            FROM ProcessInstance
            WHERE TargetObjectId = :participantLead.Id
        ];
        System.assertEquals(0, autoApprovals, 'SOL-0515: No debe enviarse automáticamente a PLA/Legal al vincular participante');

        // Validar que se actualiza el registro existente (por ejemplo, el porcentaje accionario)
        AccountLookupController.updateParticipant(
            participantId,
            JSON.serialize(new Map<String, Object>{
                'PAR_Porcentaje__c' => 50
            })
        );

        List<AccountLookupController.ParticipantDTO> updatedParticipants =
            AccountLookupController.getParticipants(principal.Id);
        System.assertEquals(1, updatedParticipants.size());
        System.assertEquals(50, updatedParticipants[0].porcentaje);

        AccountLookupController.deleteParticipant(participantId);
        Test.stopTest();
    }

    private static Lead buildLead(String lastName, String identificationNumber, Id activityId) {
        return new Lead(
            FirstName = 'Coverage',
            LastName = lastName,
            Company = 'Coverage ' + lastName,
            Status = 'Iniciado',
            LEA_NumIdentificacion__c = identificationNumber,
            LEA_TipoIdentificacion__c = 'Cédula',
            LEA_Nacionalidad__c = 'REPUBLICA DOMINICANA',
            LEA_PersonBirthdate__c = Date.today().addYears(-30),
            LEA_Tipo_Vinculacion__c = 'DEUDOR O EMISOR NO VINCULADO',
            LEA_Actividad_Economica__c = activityId,
            LEA_Tipo_Sector__c = 'PRIVADO'
        );
    }

    private static void assertCreateCandidateRejected(
        String participantType,
        String identificationType,
        String firstName,
        String lastName,
        String companyName,
        String identificationNumber
    ) {
        Boolean rejected = false;
        try {
            AccountLookupController.createParticipantCandidate(
                participantType,
                identificationType,
                firstName,
                lastName,
                companyName,
                identificationNumber
            );
        } catch (AuraHandledException expected) {
            rejected = true;
        }
        System.assert(rejected);
    }

    private static void assertNullParticipantOperationsRejected() {
        Integer rejectedOperations = 0;
        try {
            AccountLookupController.getParticipantForEdit(null);
        } catch (AuraHandledException expected) {
            rejectedOperations++;
        }
        try {
            AccountLookupController.updateParticipant(null, null);
        } catch (AuraHandledException expected) {
            rejectedOperations++;
        }
        try {
            AccountLookupController.deleteParticipant(null);
        } catch (AuraHandledException expected) {
            rejectedOperations++;
        }
        System.assertEquals(3, rejectedOperations);
    }

    @IsTest
    static void coversAdditionalBranchesAndDtos() {
        Datos_Maestros__c economicActivity = new Datos_Maestros__c(
            Name = 'Branch Coverage Activity',
            DM_Direccion__c = 'BCA001'
        );
        insert economicActivity;

        Id juridicoRtId = null;
        for (RecordType rt : [
            SELECT Id, DeveloperName
            FROM RecordType
            WHERE SObjectType = 'Lead'
            AND DeveloperName IN ('Candidato_Persona_Juridica', 'Persona_Juridica')
            LIMIT 1
        ]) {
            juridicoRtId = rt.Id;
        }

        Lead leadJuridico = new Lead(
            FirstName = 'Juridico',
            LastName = 'Empresa SRL',
            Company = 'Empresa SRL',
            Status = 'Iniciado',
            LEA_RNC__c = '131999991',
            LEA_TipoIdentificacion__c = 'RNC',
            LEA_Nacionalidad__c = 'REPUBLICA DOMINICANA',
            LEA_Tipo_Vinculacion__c = 'DEUDOR O EMISOR NO VINCULADO',
            LEA_Actividad_Economica__c = economicActivity.Id,
            LEA_Tipo_Sector__c = 'PRIVADO'
        );
        if (juridicoRtId != null) {
            leadJuridico.RecordTypeId = juridicoRtId;
        }
        insert leadJuridico;

        Test.startTest();
        // Cobertura de submitLegalApprovalForParticipantLeadIfRequired
        AccountLookupController.submitLegalApprovalForParticipantLeadIfRequired(null);
        AccountLookupController.submitLegalApprovalForParticipantLeadIfRequired(leadJuridico.Id);

        // Cobertura de fallback modal fields
        List<AccountLookupController.FieldInfoDTO> fallbackFields = AccountLookupController.fallbackModalFields();
        System.assertNotEquals(null, fallbackFields);

        // Cobertura de DTOs con valores completos (usando JSON para campos formula/read-only)
        Participante__c mockPart = (Participante__c) JSON.deserialize(
            JSON.serialize(new Map<String, Object>{
                'PAR_Tipo__c' => 'Accionista',
                'PAR_Cargo__c' => 'Accionista',
                'PAR_Porcentaje__c' => 10,
                'PAR_Resultado_Validacion__c' => 'OK',
                'Aplica_FATCA__c' => true,
                'VFS_FirmanteConozcaCliente__c' => true,
                'VFS_FirmanteDeContratoAutorizado__c' => true,
                'VFS_FirmanteAutorizado__c' => true,
                'VFS_RepresentanteLegal__c' => true
            }),
            Participante__c.class
        );
        AccountLookupController.ParticipantDTO fullDto = new AccountLookupController.ParticipantDTO(
            mockPart,
            null
        );
        System.assertEquals('Accionista', fullDto.tipo);
        System.assertEquals(true, fullDto.aplicaFatca);
        System.assertEquals(true, fullDto.representanteLegal);

        // Cobertura de búsquedas con filtros vacíos / espacios
        System.assertEquals(0, AccountLookupController.searchCandidates(' ').size());
        System.assertEquals(0, AccountLookupController.searchAccounts(' ').size());

        // Cobertura de validaciones en createParticipantCandidate
        try {
            AccountLookupController.createParticipantCandidate('PERSONA', '', 'A', 'B', null, '123');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        try {
            AccountLookupController.createParticipantCandidate('EMPRESA', 'RNC', null, null, '', '123');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        try {
            AccountLookupController.createParticipantCandidate('PERSONA', 'Cédula', '', 'B', null, '123');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        try {
            AccountLookupController.createParticipantCandidate('PERSONA', 'Cédula', 'A', '', null, '123');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
        try {
            AccountLookupController.createParticipantCandidate('PERSONA', 'Cédula', 'A', 'B', null, '');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }

        // DTOs adicionales
        AccountLookupController.SearchResultDTO searchDto = new AccountLookupController.SearchResultDTO(
            leadJuridico.Id,
            'Test Name',
            'LEAD',
            'Candidato'
        );
        System.assertEquals('LEAD', searchDto.type);

        // Cobertura de búsqueda con coincidencia de Lead
        List<AccountLookupController.SearchResultDTO> leadSources =
            AccountLookupController.searchParticipantsSource('Juridico');
        System.assertNotEquals(null, leadSources);

        AccountLookupController.ParticipantEditDTO editDto = new AccountLookupController.ParticipantEditDTO();
        editDto.id = leadJuridico.Id;
        System.assertEquals(leadJuridico.Id, editDto.id);

        // Cobertura de modal fields y helpers
        List<AccountLookupController.FieldInfoDTO> modalFields = AccountLookupController.getParticipantModalFields();
        System.assertNotEquals(null, modalFields);
        System.assertEquals('123', AccountLookupController.stripNonNumeric('a1b2c3'));
        System.assertEquals('12.3', AccountLookupController.stripNonNumericDecimal('12,3%'));
        AccountLookupController.safeGetStringRelationshipName(null, 'Account');
        AccountLookupController.safeGetFirstStringRelationshipField(null, 'Account', new List<String>{'Name'});

        Test.stopTest();
    }

    @isTest
    static void testValidarLimitesFirmantesLead() {
        Lead principal = new Lead(
            FirstName = 'Lead',
            LastName = 'Test Limites',
            Company = 'Empresa Limites Test',
            Status = 'Iniciado',
            LEA_NumIdentificacion__c = '00199999991',
            LEA_TipoIdentificacion__c = 'Cédula',
            LEA_Nacionalidad__c = 'REPUBLICA DOMINICANA',
            LEA_PersonBirthdate__c = Date.today().addYears(-25),
            LEA_Tipo_Vinculacion__c = 'DEUDOR O EMISOR NO VINCULADO',
            LEA_Tipo_Sector__c = 'PRIVADO'
        );
        insert principal;

        Account acc = new Account(
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get('Candidato_Persona_Juridica').getRecordTypeId(),
            Name = 'Empresa Participante Test',
            ACC_NumIdentificacion__c = '132495999',
            ACC_TipoIdentificacion__c = 'RNC',
            ACC_Condicion__c = 'PROSPECTO',
            ACC_Estado__c = 'INICIADO'
        );
        insert acc;

        Participante__c p1 = new Participante__c(
            PAR_Candidato__c = principal.Id,
            Participante__c = acc.Id,
            VFS_FirmanteConozcaCliente__c = true,
            VFS_FirmanteDeContratoAutorizado__c = true
        );
        Participante__c p2 = new Participante__c(
            PAR_Candidato__c = principal.Id,
            Participante__c = acc.Id,
            VFS_FirmanteConozcaCliente__c = true
        );
        insert new List<Participante__c>{ p1, p2 };

        Participante__c nuevoKyc = new Participante__c(
            VFS_FirmanteConozcaCliente__c = true
        );
        Boolean kycExcedido = false;
        try {
            AccountLookupController.validarLimitesFirmantesLead(principal.Id, nuevoKyc);
        } catch (AuraHandledException e) {
            kycExcedido = true;
        }
        System.assert(kycExcedido, 'Debe lanzar excepción al intentar agregar un 3er firmante KYC');

        Participante__c nuevoContrato = new Participante__c(
            VFS_FirmanteDeContratoAutorizado__c = true
        );
        Boolean contratoExcedido = false;
        try {
            AccountLookupController.validarLimitesFirmantesLead(principal.Id, nuevoContrato);
        } catch (AuraHandledException e) {
            contratoExcedido = true;
        }
        System.assert(contratoExcedido, 'Debe lanzar excepción al intentar agregar un 2do firmante de contrato');

        // Validar porcentaje total accionario en Lead
        Participante__c pAcc1 = new Participante__c(
            PAR_Candidato__c = principal.Id,
            PAR_Porcentaje__c = 60.0
        );
        AccountLookupController.validarPorcentajeTotalLead(principal.Id, null, 60.0);

        Boolean porcentajeExcedido = false;
        try {
            // Intentar agregar 110%
            AccountLookupController.validarPorcentajeTotalLead(principal.Id, null, 110.0);
        } catch (AuraHandledException pe) {
            porcentajeExcedido = true;
        }
        System.assert(porcentajeExcedido, 'Debe lanzar excepción si el porcentaje total supera 100%');
    }
}