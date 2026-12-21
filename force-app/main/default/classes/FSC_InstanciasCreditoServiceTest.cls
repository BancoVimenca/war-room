@IsTest
private class FSC_InstanciasCreditoServiceTest {
    @TestSetup
    static void prepararDatos() {
        Set<String> nombres = new Set<String>();
        for (String producto : new List<String>{'Consumo', 'Hipotecario', 'Vehiculo', 'PYME'}) {
            for (String rol : new List<String>{'AnalistasDeCredito', 'Supervisores', 'ComiteII', 'ComiteIII'}) {
                nombres.add('FSC_Cola' + rol + '_' + producto);
            }
            if (producto != 'PYME') {
                nombres.add('FSC_ColaSubgerentes_' + producto);
                nombres.add('FSC_ColaGerentes_' + producto);
            }
        }
        for (String rol : new List<String>{'VPEjecutivo', 'VPBancaEmpresarial', 'VPBancaPersonal'}) nombres.add('FSC_Cola' + rol + '_PYME');
        Map<String, Group> colas = new Map<String, Group>();
        for (Group cola : [SELECT Id, DeveloperName FROM Group WHERE DeveloperName IN :nombres AND Type = 'Queue']) colas.put(cola.DeveloperName, cola);
        List<Group> nuevas = new List<Group>();
        for (String nombre : nombres) if (!colas.containsKey(nombre)) nuevas.add(new Group(Name = nombre, DeveloperName = nombre, Type = 'Queue'));
        insert nuevas;
        for (Group cola : nuevas) colas.put(cola.DeveloperName, cola);

        String oficina;
        for (Schema.PicklistEntry valor : User.USE_Oficina__c.getDescribe().getPicklistValues()) {
            if (valor.isActive()) { oficina = valor.getValue(); break; }
        }
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert new Datos_Maestros__c(Name = 'Oficina instancias test', DM_Codigo_Oficina__c = oficina, DM_Tipo__c = 'Oficina');
        }
        User supervisor = new User(LastName = 'Supervisor Instancias Test', Alias = 'instsup',
            Email = 'instancias@example.invalid', Username = 'instancias.' + UserInfo.getOrganizationId() + '.' + System.now().getTime() + '@example.invalid',
            ProfileId = UserInfo.getProfileId(), TimeZoneSidKey = 'America/Santo_Domingo', LocaleSidKey = 'es_DO',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'es', USE_Codigo__c = 'TESTINST',
            USE_Oficina__c = oficina, Canal_Atencion__c = 'TELEASISTENCIA');
        System.runAs(new User(Id = UserInfo.getUserId())) { insert supervisor; }
        Set<Id> existentes = new Set<Id>();
        Set<Id> colasIds = new Set<Id>();
        for (Group cola : colas.values()) colasIds.add(cola.Id);
        for (GroupMember miembro : [SELECT GroupId FROM GroupMember WHERE GroupId IN :colasIds AND UserOrGroupId = :UserInfo.getUserId()]) existentes.add(miembro.GroupId);
        List<GroupMember> miembros = new List<GroupMember>();
        for (Id cola : colasIds) if (!existentes.contains(cola)) miembros.add(new GroupMember(GroupId = cola, UserOrGroupId = UserInfo.getUserId()));
        miembros.add(new GroupMember(GroupId = colas.get('FSC_ColaSupervisores_Consumo').Id, UserOrGroupId = supervisor.Id));
        Group grupo = new Group(Name = 'Instancias test', DeveloperName = 'FSC_InstanciasCreditoTest', Type = 'Regular');
        insert grupo;
        miembros.add(new GroupMember(GroupId = grupo.Id, UserOrGroupId = UserInfo.getUserId()));
        miembros.add(new GroupMember(GroupId = colas.get('FSC_ColaAnalistasDeCredito_Consumo').Id, UserOrGroupId = grupo.Id));
        insert miembros;

        Id permiso = [SELECT Id FROM PermissionSet WHERE Name = 'FSC_PS_Administrador' LIMIT 1].Id;
        if ([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSetId = :permiso] == 0) {
            insert new PermissionSetAssignment(AssigneeId = UserInfo.getUserId(), PermissionSetId = permiso);
        }
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert new Account(Name = 'Cuenta instancias test', ACC_NumIdentificacion__c = '00108803610');
        }
    }

    private static ResidentialLoanApplication solicitud(String producto, Decimal monto) {
        // La política del producto se prueba en su propia clase.
        FSC_CreditPolicyGuard.bypassInTests = true;
        return new ResidentialLoanApplication(Name = 'Instancias test ' + monto,
            AccountId = [SELECT Id FROM Account WHERE Name = 'Cuenta instancias test' LIMIT 1].Id,
            RecordTypeId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName().get('FSC_Solicitud_Credito_' + producto).getRecordTypeId(),
            Status = 'En proceso', FSC_Subestado__c = 'Análisis de crédito', FSC_Monto__c = monto,
            FSC_Moneda__c = '1', FSC_Plazo_meses__c = '24', FSC_TasaInteres__c = 14,
            FSC_Doc_Completa_Analisis__c = true, FSC_DocumentacionValidadaAnalista__c = true,
            FSC_UsuarioAnalista__c = UserInfo.getUserId());
    }

    private static List<FSC_InstanciasCreditoService.Entrada> entradas(List<ResidentialLoanApplication> solicitudes) {
        List<FSC_InstanciasCreditoService.Entrada> resultado = new List<FSC_InstanciasCreditoService.Entrada>();
        for (ResidentialLoanApplication registro : solicitudes) {
            FSC_InstanciasCreditoService.Entrada entrada = new FSC_InstanciasCreditoService.Entrada();
            entrada.solicitudId = registro.Id;
            resultado.add(entrada);
        }
        return resultado;
    }

    @IsTest
    static void resuelveLimitesDeLosCuatroProductos() {
        List<String> esperadas = new List<String>();
        List<String> obtenidas = new List<String>();
        for (String producto : new List<String>{'Consumo', 'Hipotecario', 'Vehiculo'}) {
            List<Decimal> montos = new List<Decimal>{100000, 100001, 1000000, 1000001, 7000000, 7000001, 40000000, 40000001};
            esperadas.addAll(new List<String>{'Analista', 'Analista + Subgerente o Gerente', 'Analista + Subgerente o Gerente',
                'Subgerente + Gerente', 'Subgerente + Gerente', 'Comité II', 'Comité II', 'Comité Superior'});
            for (Decimal monto : montos) obtenidas.add(FSC_InstanciasCreditoService.resolverInstancia(producto, monto));
        }
        esperadas.addAll(new List<String>{'Analista', 'Comité I', 'Comité I', 'Comité II', 'Comité II', 'Comité Superior'});
        for (Decimal monto : new List<Decimal>{499999, 500000, 2500000, 2500001, 40000000, 40000001}) obtenidas.add(FSC_InstanciasCreditoService.resolverInstancia('PYME', monto));
        System.assertEquals(esperadas, obtenidas);
    }

    @IsTest
    static void cotizaMonedasYValidaEntradas() {
        FSC_InstanciasCreditoService.Cotizacion pesos = FSC_InstanciasCreditoService.cotizar(100, '1');
        FSC_InstanciasCreditoService.Cotizacion dolares = FSC_InstanciasCreditoService.cotizar(100, '2');
        System.assert(pesos.monto == 100 && dolares.tasa > 0 && dolares.monto == 100 * dolares.tasa);
        Integer errores = 0;
        for (Decimal monto : new List<Decimal>{null, 0}) {
            try { FSC_InstanciasCreditoService.resolverInstancia('Consumo', monto); }
            catch (AuraHandledException excepcion) { errores++; }
        }
        try { FSC_InstanciasCreditoService.cotizar(100, 'ZZZ'); }
        catch (AuraHandledException excepcion) { errores++; }
        System.assert(errores == 3);
        for (String paso : new List<String>{'Analista', 'SubgerenteOGerente', 'Subgerente', 'Gerente', 'VPEjecutivo', 'VPBanca', 'ComiteII', 'ComiteSuperior'}) {
            System.assert(String.isNotBlank(FSC_InstanciasCreditoService.rol(paso)));
        }
    }

    @IsTest
    static void iniciaInstanciasSinDuplicarProcesos() {
        List<ResidentialLoanApplication> solicitudes = new List<ResidentialLoanApplication>();
        for (Decimal monto : new List<Decimal>{50000, 250000, 1500000, 30000000, 120000000}) solicitudes.add(solicitud('Consumo', monto));
        solicitudes.add(solicitud('PYME', 1000000));
        solicitudes.add(solicitud('PYME', 499999));
        insert solicitudes;
        List<FSC_InstanciasCreditoService.Entrada> envios = entradas(solicitudes);
        Test.startTest();
        FSC_InstanciasCreditoService.iniciar(envios);
        FSC_InstanciasCreditoService.iniciar(envios);
        Test.stopTest();
        Set<Id> ids = new Map<Id, ResidentialLoanApplication>(solicitudes).keySet();
        System.assertEquals(7, [SELECT COUNT() FROM ProcessInstance WHERE TargetObjectId IN :ids AND ProcessDefinition.DeveloperName = 'FSC_InstanciasAprobacionCredito']);
        ResidentialLoanApplication pyme = [SELECT FSC_UsuarioVPEjecutivo__c, FSC_UsuarioVPBancaEmpresarial__c, FSC_UsuarioVPBancaPersonal__c
            FROM ResidentialLoanApplication WHERE Id = :solicitudes[5].Id];
        System.assert(pyme.FSC_UsuarioVPEjecutivo__c != null && pyme.FSC_UsuarioVPBancaEmpresarial__c != null && pyme.FSC_UsuarioVPBancaPersonal__c != null);
    }

    @IsTest
    static void supervisorReemplazaYDevuelveLaMismaTarea() {
        ResidentialLoanApplication registro = solicitud('Consumo', 250000);
        registro.FSC_UsuarioSupervisor__c = [SELECT Id FROM User WHERE Alias = 'instsup' AND LastName = 'Supervisor Instancias Test' LIMIT 1].Id;
        insert registro;
        Test.startTest();
        FSC_InstanciasCreditoService.iniciar(entradas(new List<ResidentialLoanApplication>{registro}));
        ProcessInstanceWorkitem original = [SELECT Id, ActorId FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :registro.Id LIMIT 1];
        FSC_InstanciasCreditoService.reasignarAnalisis(registro.Id, true, null);
        System.assert(FSC_InstanciasCreditoService.usuariosPermitidos(registro.Id, 'Analista').contains(registro.FSC_UsuarioSupervisor__c));
        FSC_InstanciasCreditoService.reasignarAnalisis(registro.Id, false, 'Revisar antecedentes');
        Test.stopTest();
        ProcessInstanceWorkitem devuelta = [SELECT Id, ActorId FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :registro.Id LIMIT 1];
        System.assertEquals(original.Id, devuelta.Id);
        ResidentialLoanApplication guardada = [SELECT FSC_DebeRevisarSupervisor__c, FSC_DocumentacionValidadaAnalista__c, FSC_ObservacionSupervisor__c
            FROM ResidentialLoanApplication WHERE Id = :registro.Id];
        System.assert(devuelta.ActorId == original.ActorId && !guardada.FSC_DebeRevisarSupervisor__c && guardada.FSC_DocumentacionValidadaAnalista__c && guardada.FSC_ObservacionSupervisor__c == 'Revisar antecedentes');
    }

    @IsTest
    static void validaDocumentacionAntesDelReemplazo() {
        ResidentialLoanApplication registro = solicitud('Consumo', 250000);
        registro.FSC_DocumentacionValidadaAnalista__c = false;
        insert registro;
        System.assert(!FSC_InstanciasCreditoService.reasignarAnalisis(registro.Id, true, null));
        Test.startTest();
        FSC_InstanciasCreditoService.iniciar(entradas(new List<ResidentialLoanApplication>{registro}));
        Boolean rechazo = false;
        try { FSC_InstanciasCreditoService.reasignarAnalisis(registro.Id, true, null); }
        catch (AuraHandledException excepcion) { rechazo = true; }
        Test.stopTest();
        System.assert(rechazo);
    }

    @IsTest
    static void completaAprobacionConUsuarioYCondiciones() {
        ResidentialLoanApplication anterior = solicitud('Consumo', 30000000);
        anterior.Id = '0cd000000000001';
        anterior.FSC_InstanciaAprobacion__c = FSC_InstanciasCreditoService.COMITE_II;
        anterior.FSC_RevisionAnalistaCompleta__c = false;
        anterior.FSC_CreditoAprobado__c = false;
        ResidentialLoanApplication actual = anterior.clone(true, false, false, false);
        actual.FSC_RevisionAnalistaCompleta__c = true;
        actual.FSC_CreditoAprobado__c = true;
        actual.FSC_DebeRevisarSupervisor__c = true;
        Test.startTest();
        FSC_InstanciasCreditoService.completarAprobacion(new List<ResidentialLoanApplication>{actual}, new Map<Id, ResidentialLoanApplication>{anterior.Id => anterior});
        Test.stopTest();
        System.assert(actual.FSC_AprobadorFinal__c == UserInfo.getUserId() && actual.FSC_FechaAprobacionCredito__c != null && actual.FSC_CodigoAprobacion__c == '16');
        System.assert(actual.FSC_MontoAprobado__c == 30000000 && actual.FSC_PlazoMesesAprobado__c == 24 && actual.FSC_TasaInteresAprobada__c == 14 && !actual.FSC_DebeRevisarSupervisor__c);
    }

    @IsTest
    static void bloqueaDecisionesSinDocumentosYCambiosDeMonto() {
        ResidentialLoanApplication anterior = solicitud('Consumo', 1500000);
        anterior.Id = '0cd000000000001';
        anterior.FSC_InstanciaAprobacion__c = FSC_InstanciasCreditoService.GERENCIA;
        anterior.FSC_RevisionAnalistaCompleta__c = false;
        anterior.FSC_CreditoAprobado__c = false;
        ResidentialLoanApplication sinDocumentos = anterior.clone(true, false, false, false);
        sinDocumentos.FSC_RevisionAnalistaCompleta__c = true;
        sinDocumentos.FSC_DocumentacionValidadaAnalista__c = false;
        ResidentialLoanApplication cambioMonto = anterior.clone(true, false, false, false);
        cambioMonto.FSC_Monto__c = 1600000;
        ResidentialLoanApplication cambioInstancia = anterior.clone(true, false, false, false);
        cambioInstancia.FSC_RevisionAnalistaCompleta__c = true;
        cambioInstancia.FSC_Monto__c = 250000;
        Test.startTest();
        FSC_InstanciasCreditoService.completarAprobacion(new List<ResidentialLoanApplication>{sinDocumentos, cambioMonto, cambioInstancia}, new Map<Id, ResidentialLoanApplication>{anterior.Id => anterior});
        Test.stopTest();
        System.assert(sinDocumentos.hasErrors() && cambioMonto.hasErrors() && cambioInstancia.hasErrors());
    }

    @IsTest
    static void permiteDevolucionSupervisorSinBloquearPorMontoComite() {
        ResidentialLoanApplication anterior = solicitud('Consumo', 1500000);
        anterior.Id = '0cd000000000001';
        anterior.FSC_InstanciaAprobacion__c = FSC_InstanciasCreditoService.GERENCIA;
        anterior.FSC_Subestado__c = 'Análisis de crédito';
        anterior.FSC_DebeRevisarSupervisor__c = true;
        anterior.FSC_MontoComite__c = null;
        ResidentialLoanApplication actual = anterior.clone(true, false, false, false);
        actual.FSC_DebeRevisarSupervisor__c = false;
        actual.FSC_MontoComite__c = 1500000;
        Test.startTest();
        FSC_InstanciasCreditoService.completarAprobacion(
            new List<ResidentialLoanApplication>{actual},
            new Map<Id, ResidentialLoanApplication>{anterior.Id => anterior}
        );
        Test.stopTest();
        System.assert(!actual.hasErrors(), 'No debe bloquear la devolución de Supervisor a Analista cuando solo cambia FSC_DebeRevisarSupervisor__c.');
    }

    @IsTest
    static void ignoraEntradasSinSolicitud() {
        Test.startTest();
        FSC_InstanciasCreditoService.iniciar(new List<FSC_InstanciasCreditoService.Entrada>{null, new FSC_InstanciasCreditoService.Entrada()});
        String paso = FSC_InstanciasCreditoService.pasoPendiente(null);
        Test.stopTest();
        System.assert(String.isBlank(paso));
    }

    @IsTest
    static void cambiaInstanciaManualSubiendoYBajandoEnLasTresSubetapasPrevias() {
        ResidentialLoanApplication consumo = solicitud('Consumo', 80000);
        consumo.FSC_DocumentacionValidadaAnalista__c = false;
        ResidentialLoanApplication pyme = solicitud('PYME', 1500000);
        insert new List<ResidentialLoanApplication>{consumo, pyme};

        FSC_InstanciasCreditoService.iniciar(entradas(new List<ResidentialLoanApplication>{consumo, pyme}));
        ProcessInstanceWorkitem wiOriginal = [
            SELECT Id, ActorId
            FROM ProcessInstanceWorkitem
            WHERE ProcessInstance.TargetObjectId = :consumo.Id
            LIMIT 1
        ];

        Test.startTest();
        // 1. En Validación de Documentos: subir Consumo de Analista a Comité I (prueba respaldo VP hacia PYME)
        FSC_InstanciasCreditoService.cambiarInstanciaManual(
            consumo.Id,
            FSC_InstanciasCreditoService.COMITE_I,
            'Escalamiento preventivo por riesgo sectorial',
            UserInfo.getUserId()
        );
        // 2. Pasar a Realizar Evaluación y cambiar a Comité Superior
        update new ResidentialLoanApplication(
            Id = consumo.Id,
            FSC_DocumentacionValidadaAnalista__c = true,
            FSC_SubetapaAnalisis__c = 'Realizar Evaluación'
        );
        FSC_InstanciasCreditoService.cambiarInstanciaManual(
            consumo.Id,
            FSC_InstanciasCreditoService.SUPERIOR,
            'Requiere Comité Superior por exposición vinculada',
            UserInfo.getUserId()
        );
        // 3. Pasar a En Revisión Supervisor y bajar a Subgerente + Gerente
        update new ResidentialLoanApplication(
            Id = consumo.Id,
            FSC_DebeRevisarSupervisor__c = true,
            FSC_SubetapaAnalisis__c = 'En Revisión Supervisor'
        );
        FSC_InstanciasCreditoService.cambiarInstanciaManual(
            consumo.Id,
            FSC_InstanciasCreditoService.GERENCIA,
            'Ajuste a instancia de Gerencia tras revisión de garantías',
            UserInfo.getUserId()
        );
        // 4. Bajar PYME de Comité I a Analista + Subgerente o Gerente y luego a Analista
        FSC_InstanciasCreditoService.cambiarInstanciaManual(
            pyme.Id,
            FSC_InstanciasCreditoService.ANALISTA_GERENCIA,
            'Bajada a Gerencia autorizada',
            UserInfo.getUserId()
        );
        FSC_InstanciasCreditoService.cambiarInstanciaManual(
            pyme.Id,
            FSC_InstanciasCreditoService.ANALISTA,
            'Bajada final a Analista',
            UserInfo.getUserId()
        );
        Test.stopTest();

        ResidentialLoanApplication consumoFinal = [
            SELECT
                FSC_InstanciaAprobacion__c,
                FSC_InstanciaAsignadaManual__c,
                FSC_InstanciaOriginal__c,
                FSC_MotivoCambioInstancia__c,
                FSC_UsuarioCambioInstancia__c,
                FSC_FechaCambioInstancia__c,
                FSC_UsuarioSubgerente__c,
                FSC_UsuarioGerente__c,
                FSC_UsuarioComite__c,
                FSC_UsuarioVPEjecutivo__c
            FROM ResidentialLoanApplication
            WHERE Id = :consumo.Id
        ];
        System.assertEquals(FSC_InstanciasCreditoService.GERENCIA, consumoFinal.FSC_InstanciaAprobacion__c);
        System.assertEquals(true, consumoFinal.FSC_InstanciaAsignadaManual__c);
        System.assertEquals(FSC_InstanciasCreditoService.ANALISTA, consumoFinal.FSC_InstanciaOriginal__c);
        System.assertEquals('Ajuste a instancia de Gerencia tras revisión de garantías', consumoFinal.FSC_MotivoCambioInstancia__c);
        System.assertEquals(UserInfo.getUserId(), consumoFinal.FSC_UsuarioCambioInstancia__c);
        System.assertNotEquals(null, consumoFinal.FSC_FechaCambioInstancia__c);
        System.assertNotEquals(null, consumoFinal.FSC_UsuarioSubgerente__c);
        System.assertNotEquals(null, consumoFinal.FSC_UsuarioGerente__c);
        System.assertEquals(null, consumoFinal.FSC_UsuarioComite__c);
        System.assertEquals(null, consumoFinal.FSC_UsuarioVPEjecutivo__c);

        ProcessInstanceWorkitem wiDespues = [
            SELECT Id, ActorId
            FROM ProcessInstanceWorkitem
            WHERE ProcessInstance.TargetObjectId = :consumo.Id
            LIMIT 1
        ];
        System.assertEquals(wiOriginal.Id, wiDespues.Id, 'Debe conservar el mismo workitem activo sin reiniciar el trabajo del analista.');

        // Validar que completarAprobacion respeta FSC_InstanciaAsignadaManual__c sin arrojar addError por discrepancia de monto
        ResidentialLoanApplication antesDecision = solicitud('Consumo', 80000);
        antesDecision.Id = consumo.Id;
        antesDecision.FSC_MontoComite__c = 80000;
        antesDecision.FSC_InstanciaAprobacion__c = consumoFinal.FSC_InstanciaAprobacion__c;
        antesDecision.FSC_InstanciaAsignadaManual__c = true;
        antesDecision.FSC_RevisionAnalistaCompleta__c = false;
        antesDecision.FSC_CreditoAprobado__c = false;
        ResidentialLoanApplication despuesDecision = antesDecision.clone(true, false, false, false);
        despuesDecision.FSC_RevisionAnalistaCompleta__c = true;
        despuesDecision.FSC_CreditoAprobado__c = true;
        FSC_InstanciasCreditoService.completarAprobacion(
            new List<ResidentialLoanApplication>{despuesDecision},
            new Map<Id, ResidentialLoanApplication>{antesDecision.Id => antesDecision}
        );
        System.assert(!despuesDecision.hasErrors(), 'No debe bloquear aprobación final cuando la instancia fue asignada manualmente.');
        System.assertEquals('15', despuesDecision.FSC_CodigoAprobacion__c, 'Debe estampar el código Abanks de la instancia manual.');

        Integer eventosAuditoria = [
            SELECT COUNT()
            FROM FSC_HistorialDevolucionCredito__c
            WHERE FSC_SolicitudDeCredito__c = :consumo.Id AND FSC_TipoEvento__c = 'Cambio de Comité / Instancia'
        ];
        System.assertEquals(3, eventosAuditoria);
    }

    @IsTest
    static void bloqueaCambioInstanciaCuandoYaEntroAComiteOPorValidaciones() {
        ResidentialLoanApplication rla = solicitud('Consumo', 300000);
        insert rla;
        FSC_InstanciasCreditoService.iniciar(entradas(new List<ResidentialLoanApplication>{rla}));

        Integer fallos = 0;
        try { FSC_InstanciasCreditoService.cambiarInstanciaManual(null, 'Comité II', 'Motivo', null); }
        catch (AuraHandledException ex) { fallos++; }
        try { FSC_InstanciasCreditoService.cambiarInstanciaManual(rla.Id, 'Instancia Inexistente', 'Motivo', null); }
        catch (AuraHandledException ex) { fallos++; }
        try { FSC_InstanciasCreditoService.cambiarInstanciaManual(rla.Id, 'Comité II', '', null); }
        catch (AuraHandledException ex) { fallos++; }
        try { FSC_InstanciasCreditoService.cambiarInstanciaManual(rla.Id, FSC_InstanciasCreditoService.ANALISTA_GERENCIA, 'Misma instancia', null); }
        catch (AuraHandledException ex) { fallos++; }

        // Simular que ya entró a Comité o Instancia de Aprobación
        update new ResidentialLoanApplication(Id = rla.Id, FSC_SubetapaAnalisis__c = 'Comité o Instancia de Aprobación');
        try { FSC_InstanciasCreditoService.cambiarInstanciaManual(rla.Id, 'Comité II', 'Intento tardío', null); }
        catch (AuraHandledException ex) { fallos++; }

        System.assertEquals(5, fallos, 'Deben rechazarse todas las invocaciones inválidas o fuera de etapa.');
    }
}