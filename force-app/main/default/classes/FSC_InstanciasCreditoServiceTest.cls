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
    static void ignoraEntradasSinSolicitud() {
        Test.startTest();
        FSC_InstanciasCreditoService.iniciar(new List<FSC_InstanciasCreditoService.Entrada>{null, new FSC_InstanciasCreditoService.Entrada()});
        String paso = FSC_InstanciasCreditoService.pasoPendiente(null);
        Test.stopTest();
        System.assert(String.isBlank(paso));
    }

    @IsTest static void comercialRespetaRangosSinFallback() {
        System.assertEquals('Instancia D', FSC_InstanciasCreditoService.resolverInstancia('Comercial',500000));
        System.assertEquals('Instancia D', FSC_InstanciasCreditoService.resolverInstancia('Comercial',5000000));
        System.assertEquals(null,FSC_InstanciasCreditoService.resolverInstancia('Comercial',5000000.50));
        System.assertEquals('Comité I',FSC_InstanciasCreditoService.resolverInstancia('Comercial',5000001));
        System.assertEquals('Comité I',FSC_InstanciasCreditoService.resolverInstancia('Comercial',15000000));
        System.assertEquals(null,FSC_InstanciasCreditoService.resolverInstancia('Comercial',15000000.50));
        System.assertEquals('Comité II',FSC_InstanciasCreditoService.resolverInstancia('Comercial',15000001));
        System.assertEquals('Comité II',FSC_InstanciasCreditoService.resolverInstancia('Comercial',40000000));
        System.assertEquals(null,FSC_InstanciasCreditoService.resolverInstancia('Comercial',40000000.50));
        System.assertEquals('Comité Superior',FSC_InstanciasCreditoService.resolverInstancia('Comercial',40000001));
        System.assertEquals('Comité Superior',FSC_InstanciasCreditoService.resolverInstancia('Comercial',100000000));
        for(Decimal amount:new List<Decimal>{null,0,499999,100000001})
            System.assertEquals(null,FSC_InstanciasCreditoService.resolverInstancia('Comercial',amount));
        System.assertEquals('Analista',FSC_InstanciasCreditoService.resolverInstancia('PYME',499999));
        System.assertEquals('Comité I',FSC_InstanciasCreditoService.resolverInstancia('PYME',500000));
        System.assertEquals('Subgerente + Gerente',FSC_InstanciasCreditoService.resolverInstancia('Consumo',2000000));
    }
    @IsTest static void comercialExigeMembresiaYPermiso() {
        Group root=new Group(Name='HU003 root',Type='Regular');
        Group nested=new Group(Name='HU003 nested',Type='Regular');insert new List<Group>{root,nested};
        insert new List<GroupMember>{new GroupMember(GroupId=root.Id,UserOrGroupId=nested.Id),
            new GroupMember(GroupId=nested.Id,UserOrGroupId=UserInfo.getUserId())};
        System.assert(FSC_RandomQueueApproverAction.collectCandidatePrincipalIds(root.Id).contains(UserInfo.getUserId()));
        System.assertEquals(0,FSC_RandomQueueApproverAction.eligibleUsers(root.Id,'HU003_PermisoInexistente').size());
        PermissionSet ps = new PermissionSet(Name='HU003_Facultad',Label='HU003 Facultad'); insert ps;
        Id permissionId = [SELECT Id FROM CustomPermission WHERE DeveloperName='FSC_CP_Analista_Credito' LIMIT 1].Id;
        insert new SetupEntityAccess(ParentId=ps.Id,SetupEntityId=permissionId);
        insert new PermissionSetAssignment(PermissionSetId=ps.Id,AssigneeId=UserInfo.getUserId());
        System.assert(FSC_RandomQueueApproverAction.eligibleUsers(root.Id,'FSC_CP_Analista_Credito').contains(UserInfo.getUserId()),
            'La elegibilidad combina membresía anidada, usuario activo y permiso funcional.');
        System.assertEquals(FSC_InstanciasCreditoService.usuariosComerciales('InstanciaD'), FSC_InstanciasCreditoService.usuariosComerciales('Instancia D'));
        System.assertEquals(0,FSC_InstanciasCreditoService.usuariosComerciales('desconocido').size());
    }
    @IsTest static void comercialBloqueaEnvioSinCambiarEtapa() {
        Account a=new Account(Name='HU003 prueba');insert a;
        ResidentialLoanApplication r=new ResidentialLoanApplication(Name='HU003 comercial',AccountId=a.Id,
            RecordTypeId=Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName().get('FSC_Solicitud_Credito_Comercial').getRecordTypeId(),
            Status='En proceso',FSC_Subestado__c='Recepción de documentos – Análisis',FSC_Monto__c=2000000,FSC_Moneda__c='2');
        insert r;
        FSC_InstanciasCreditoService.Entrada e=new FSC_InstanciasCreditoService.Entrada();e.solicitudId=r.Id;
        Test.startTest();
        for (Integer i=0; i<2; i++) {
            try {
                FSC_InstanciasCreditoService.iniciar(new List<FSC_InstanciasCreditoService.Entrada>{e});
                System.assert(false,'Debe bloquear el envío sin candidatos.');
            } catch (FSC_InstanciasCreditoService.AsignacionComercialPendienteException ex) {
                System.assert(ex.getMessage().contains('P08'));
                System.assert(ex.getMessage().contains('cotización'));
            }
        }
        Test.stopTest();
        r=[SELECT FSC_Subestado__c,FSC_UsuarioAnalista__c,OwnerId FROM ResidentialLoanApplication WHERE Id=:r.Id];
        System.assertEquals('Recepción de documentos – Análisis',r.FSC_Subestado__c);
        System.assertEquals(null,r.FSC_UsuarioAnalista__c);
        System.assertEquals(UserInfo.getUserId(),r.OwnerId);
        System.assertEquals(0,[SELECT COUNT() FROM ProcessInstance WHERE TargetObjectId=:r.Id]);
    }

    @IsTest static void comercialUnRepresentantePorInstancia() {
        List<Group> queues=[SELECT Id,DeveloperName FROM Group WHERE Type='Queue' AND DeveloperName IN ('FSC_ColaAnalistasDeCredito_Comercial','FSC_ColaInstanciaD_Comercial','FSC_ColaComiteI_Comercial','FSC_ColaComiteII_Comercial','FSC_ColaComiteIII_Comercial')];
        System.assertEquals(5,queues.size());
        for(Group q:queues) if([SELECT COUNT() FROM GroupMember WHERE GroupId=:q.Id AND UserOrGroupId=:UserInfo.getUserId()]==0)
            insert new GroupMember(GroupId=q.Id,UserOrGroupId=UserInfo.getUserId());
        for(PermissionSet p:[SELECT Id FROM PermissionSet WHERE Name IN ('FSC_PS_Analista_Credito','FSC_PS_Comite_Credito')])
            if([SELECT COUNT() FROM PermissionSetAssignment WHERE PermissionSetId=:p.Id AND AssigneeId=:UserInfo.getUserId()]==0)
                insert new PermissionSetAssignment(PermissionSetId=p.Id,AssigneeId=UserInfo.getUserId());
        System.runAs(new User(Id=UserInfo.getUserId())) {
            List<ResidentialLoanApplication> requests=new List<ResidentialLoanApplication>();
            for(Decimal amount:new List<Decimal>{2000000,10000000,20000000,50000000}) requests.add(solicitud('Comercial',amount));
            for (ResidentialLoanApplication r : requests) r.FSC_DeudaConsolidadaBV__c = 0;
            insert requests;
            Test.startTest();
            FSC_InstanciasCreditoService.iniciar(entradas(requests));
            Set<Id> ids=new Map<Id,ResidentialLoanApplication>(requests).keySet();
            List<ProcessInstanceWorkitem> first=[SELECT Id,ActorId FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId IN :ids];
            System.assertEquals(4,first.size());
            for(ProcessInstanceWorkitem w:first) {
                Approval.ProcessWorkitemRequest req=new Approval.ProcessWorkitemRequest();req.setWorkitemId(w.Id);req.setAction('Approve');
                System.assert(Approval.process(req).isSuccess());
            }
            List<ProcessInstanceWorkitem> representatives=[SELECT Id,ActorId,ProcessInstanceId FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId IN :ids];
            System.assertEquals(4,representatives.size(),'Un único representante después del Analista para cada instancia.');
            Set<String> stages=new Set<String>();
            for(ProcessInstanceWorkitem w:representatives) {
                System.assertEquals(UserInfo.getUserId(),w.ActorId);stages.add(FSC_InstanciasCreditoService.pasoPendiente(w.ProcessInstanceId));
                Approval.ProcessWorkitemRequest req=new Approval.ProcessWorkitemRequest();req.setWorkitemId(w.Id);req.setAction('Approve');
                System.assert(Approval.process(req).isSuccess());
            }
            System.assertEquals(new Set<String>{'InstanciaD','ComiteIComercial','ComiteII','ComiteSuperior'},stages);
            System.assertEquals(0,[SELECT COUNT() FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId IN :ids]);
            System.assertEquals(4,[SELECT COUNT() FROM ResidentialLoanApplication WHERE Id IN :ids AND FSC_CreditoAprobado__c=true]);
            FSC_ActaComiteDownloadAction.Request acta = new FSC_ActaComiteDownloadAction.Request();
            acta.actaDate = Date.today();
            List<FSC_ActaComiteDownloadAction.Response> urls = FSC_ActaComiteDownloadAction.generateUrl(new List<FSC_ActaComiteDownloadAction.Request>{acta});
            System.assertEquals(4,urls[0].totalApplications,'El acta por fecha debe incluir también Instancia D.');
            System.assert( urls[0].success && String.isNotBlank(urls[0].pdfUrl));
            FSC_ActaComitePDFController.ActaDocumentData data = FSC_ActaComitePDFController.getActaDocumentData(Date.today());
            Integer rows = 0;
            for (FSC_ActaComitePDFController.ActaSection section : data.seccionesActa) rows += section.solicitudes.size();
            System.assertEquals(4,rows,'El editor reutilizado debe recibir los cuatro expedientes comerciales.');

            Test.stopTest();
        }
    }
    @IsTest static void comercialNoInterpretaExposicionVaciaComoCero() {
        ResidentialLoanApplication r=solicitud('Comercial',2000000);
        r.FSC_DeudaConsolidadaBV__c=null;
        try { FSC_InstanciasCreditoService.validarCasoComercial(r,false); System.assert(false,'Falta exposición comparable.'); }
        catch (FSC_InstanciasCreditoService.AsignacionComercialPendienteException ex) { System.assert(ex.getMessage().contains('exposición')); }
    }
}