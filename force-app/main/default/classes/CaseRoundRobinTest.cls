@IsTest
private class CaseRoundRobinTest {
    private static Group createCaseQueue(String suffix) {
        Group queue = new Group(
            Name = 'Case coverage queue ' + suffix,
            DeveloperName = 'Case_Coverage_Queue_' + suffix,
            Type = 'Queue'
        );
        insert queue;
        insert new QueueSobject(QueueId = queue.Id, SobjectType = 'Case');
        return queue;
    }

    @IsTest
    static void assignsCreatorInsteadOfRoundRobinOnInsert() {
        Case newCase = new Case();

        CaseRoundRobin.assignCreatorOnInsert(null);
        CaseRoundRobin.assignCreatorOnInsert(new List<Case>{ null, newCase });

        System.assertEquals(UserInfo.getUserId(), newCase.Asignado_a__c);
    }

    @IsTest
    static void technicalUpdateDoesNotRunRoundRobin() {
        Id caseId = '500000000000001AAA';
        Case oldCase = new Case(Id = caseId, Status = 'Crear Solicitud');
        Case currentCase = new Case(
            Id = caseId,
            Status = 'Crear Solicitud',
            OwnerId = UserInfo.getUserId(),
            Asignado_a__c = UserInfo.getUserId()
        );

        CaseRoundRobin.assignRandomOwnerFromQueue(null, null);
        CaseRoundRobin.assignRandomOwnerFromQueue(
            new List<Case>{ currentCase },
            new Map<Id, Case>{ caseId => oldCase }
        );

        System.assertEquals(
            UserInfo.getUserId(),
            currentCase.Asignado_a__c,
            'Una actualización sin cambio de etapa debe conservar al creador.'
        );
    }

    @IsTest
    static void assignsDirectActiveQueueMember() {
        Group queue = createCaseQueue('Direct');
        insert new GroupMember(GroupId = queue.Id, UserOrGroupId = UserInfo.getUserId());
        Case queuedCase = new Case(OwnerId = queue.Id);

        Test.startTest();
        CaseRoundRobin.assignRandomOwnerFromQueue(null);
        CaseRoundRobin.assignRandomOwnerFromQueue(new List<Case>());
        CaseRoundRobin.assignRandomOwnerFromQueue(
            new List<Case>{ new Case(OwnerId = UserInfo.getUserId()), queuedCase }
        );
        Test.stopTest();

        System.assertEquals(UserInfo.getUserId(), queuedCase.Asignado_a__c);
        System.assertEquals(queue.Id, queuedCase.OwnerId);
    }

    @IsTest
    static void assignsMemberFromNestedPublicGroups() {
        Group queue = createCaseQueue('Nested');
        Group firstLevel = new Group(
            Name = 'Coverage first level',
            DeveloperName = 'Coverage_First_Level',
            Type = 'Regular'
        );
        Group secondLevel = new Group(
            Name = 'Coverage second level',
            DeveloperName = 'Coverage_Second_Level',
            Type = 'Regular'
        );
        insert new List<Group>{ firstLevel, secondLevel };
        insert new List<GroupMember>{
            new GroupMember(GroupId = queue.Id, UserOrGroupId = firstLevel.Id),
            new GroupMember(GroupId = firstLevel.Id, UserOrGroupId = secondLevel.Id),
            new GroupMember(GroupId = secondLevel.Id, UserOrGroupId = UserInfo.getUserId())
        };
        Case queuedCase = new Case(OwnerId = queue.Id);

        Test.startTest();
        CaseRoundRobin.assignRandomOwnerFromQueue(new List<Case>{ queuedCase });
        Test.stopTest();

        System.assertEquals(UserInfo.getUserId(), queuedCase.Asignado_a__c);
    }

    @IsTest
    static void leavesCaseUnassignedWhenQueueHasNoMembers() {
        Group queue = createCaseQueue('Empty');
        Case queuedCase = new Case(OwnerId = queue.Id);

        CaseRoundRobin.assignRandomOwnerFromQueue(new List<Case>{ queuedCase });

        System.assertEquals(null, queuedCase.Asignado_a__c);
    }

    @IsTest
    static void reassignsFromNewQueueOnStatusAdvanceAndPreservesSameQueue() {
        Group originQueue = createCaseQueue('Origin');
        Group targetQueue = createCaseQueue('Target');
        insert new GroupMember(GroupId = targetQueue.Id, UserOrGroupId = UserInfo.getUserId());

        Id caseChangingQueueId = '500000000000002AAA';
        Case oldCaseChangingQueue = new Case(
            Id = caseChangingQueueId,
            Status = 'Crear Solicitud',
            OwnerId = originQueue.Id,
            Asignado_a__c = null
        );
        Case newCaseChangingQueue = new Case(
            Id = caseChangingQueueId,
            Status = 'Validación',
            OwnerId = targetQueue.Id,
            Asignado_a__c = null
        );

        Id caseSameQueueId = '500000000000003AAA';
        Case oldCaseSameQueue = new Case(
            Id = caseSameQueueId,
            Status = 'Crear Solicitud',
            OwnerId = originQueue.Id,
            Asignado_a__c = UserInfo.getUserId()
        );
        Case newCaseSameQueue = new Case(
            Id = caseSameQueueId,
            Status = 'Validación',
            OwnerId = originQueue.Id,
            Asignado_a__c = null
        );

        Test.startTest();
        CaseRoundRobin.assignRandomOwnerFromQueue(
            new List<Case>{ newCaseChangingQueue, newCaseSameQueue },
            new Map<Id, Case>{
                caseChangingQueueId => oldCaseChangingQueue,
                caseSameQueueId => oldCaseSameQueue
            }
        );
        Test.stopTest();

        System.assertEquals(
            UserInfo.getUserId(),
            newCaseChangingQueue.Asignado_a__c,
            'Al cambiar de cola en un avance de etapa debe asignar a un usuario activo de la cola destino.'
        );
        System.assertEquals(
            UserInfo.getUserId(),
            newCaseSameQueue.Asignado_a__c,
            'Si la etapa siguiente mantiene la misma cola debe conservar al usuario asignado previo.'
        );
    }

    @IsTest
    static void assignsAgentforceQueueCaseOnInsert() {
        Group queue = createCaseQueue('Teleasistencia');
        insert new GroupMember(
            GroupId = queue.Id,
            UserOrGroupId = UserInfo.getUserId()
        );

        Case agentforceCase = new Case(
            Origin = 'Agentforce',
            OwnerId = queue.Id
        );

        Test.startTest();
        CaseRoundRobin.assignCreatorOnInsert(new List<Case>{ agentforceCase });
        Test.stopTest();

        System.assertEquals(UserInfo.getUserId(), agentforceCase.Asignado_a__c, 'Debe asignar por Round Robin al usuario de la cola');
    }

    @IsTest
    static void preservesCreatorWhenReturnedToOrigin() {
        Group queue = createCaseQueue('ReturnOrigin');
        insert new GroupMember(GroupId = queue.Id, UserOrGroupId = UserInfo.getUserId());

        Case returnedCase = (Case) JSON.deserialize(
            JSON.serialize(new Map<String, Object>{
                'Id' => '500000000000004AAA',
                'CreatedById' => UserInfo.getUserId(),
                'Status' => 'Devolver a Origen',
                'OwnerId' => queue.Id
            }),
            Case.class
        );
        Case oldCase = new Case(
            Id = returnedCase.Id,
            Status = 'Validación',
            OwnerId = UserInfo.getUserId()
        );

        Test.startTest();
        CaseRoundRobin.assignCreatorOnReturnToOrigin(null);
        CaseRoundRobin.assignCreatorOnReturnToOrigin(returnedCase);
        CaseRoundRobin.assignRandomOwnerFromQueue(
            new List<Case>{ returnedCase },
            new Map<Id, Case>{ returnedCase.Id => oldCase }
        );
        CaseRoundRobin.assignRandomOwnerFromQueue(new List<Case>{ returnedCase });
        Test.stopTest();

        System.assertEquals(
            UserInfo.getUserId(),
            returnedCase.Asignado_a__c,
            'En una devolución al origen debe conservarse el usuario creador.'
        );
    }
}