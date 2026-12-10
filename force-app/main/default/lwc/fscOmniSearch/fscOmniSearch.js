import { LightningElement, track } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import searchOmni from '@salesforce/apex/FSCOmniSearchController.searchOmni';

export default class FscOmniSearch extends NavigationMixin(LightningElement) {
    @track searchTerm = '';
    @track selectedFilter = 'ALL';
    @track isLoading = false;
    @track rawResults = {
        accounts: [],
        leads: [],
        cases: [],
        loanApplications: [],
        tasks: [],
        files: [],
        notes: [],
        totalCount: 0
    };

    searchTimeout;

    handleSearchInput(event) {
        this.searchTerm = event.target.value;
        clearTimeout(this.searchTimeout);

        if (!this.searchTerm || this.searchTerm.trim().length < 2) {
            this.rawResults = {
                accounts: [],
                leads: [],
                cases: [],
                tasks: [],
                files: [],
                notes: [],
                totalCount: 0
            };
            this.isLoading = false;
            return;
        }

        this.isLoading = true;
        this.searchTimeout = setTimeout(() => {
            this.executeSearch();
        }, 350);
    }

    handleKeyDown(event) {
        if (event.key === 'Enter') {
            clearTimeout(this.searchTimeout);
            this.executeSearch();
        }
    }

    handleClear() {
        this.searchTerm = '';
        this.rawResults = {
            accounts: [],
            leads: [],
            cases: [],
            tasks: [],
            files: [],
            notes: [],
            totalCount: 0
        };
        this.isLoading = false;
    }

    executeSearch() {
        if (!this.searchTerm || this.searchTerm.trim().length < 2) {
            this.isLoading = false;
            return;
        }

        this.isLoading = true;
        searchOmni({ searchTerm: this.searchTerm })
            .then(result => {
                this.rawResults = result || {
                    accounts: [],
                    leads: [],
                    cases: [],
                    tasks: [],
                    files: [],
                    notes: [],
                    totalCount: 0
                };
            })
            .catch(error => {
                console.error('Error en búsqueda unificada:', error);
                this.rawResults = {
                    accounts: [],
                    leads: [],
                    cases: [],
                    tasks: [],
                    files: [],
                    notes: [],
                    totalCount: 0
                };
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    handleFilterClick(event) {
        this.selectedFilter = event.currentTarget.dataset.value;
    }

    get filterOptions() {
        const counts = {
            ALL: this.rawResults.totalCount || 0,
            Account: this.rawResults.accounts ? this.rawResults.accounts.length : 0,
            Lead: this.rawResults.leads ? this.rawResults.leads.length : 0,
            Case: this.rawResults.cases ? this.rawResults.cases.length : 0,
            ResidentialLoanApplication: this.rawResults.loanApplications ? this.rawResults.loanApplications.length : 0,
            Task: this.rawResults.tasks ? this.rawResults.tasks.length : 0,
            DOCS: (this.rawResults.files ? this.rawResults.files.length : 0) +
                  (this.rawResults.notes ? this.rawResults.notes.length : 0)
        };

        return [
            {
                label: 'Todo',
                value: 'ALL',
                count: counts.ALL,
                cssClass: this.selectedFilter === 'ALL' ? 'pill-active' : 'pill-inactive'
            },
            {
                label: 'Clientes',
                value: 'Account',
                count: counts.Account,
                cssClass: this.selectedFilter === 'Account' ? 'pill-active' : 'pill-inactive'
            },
            {
                label: 'Prospectos',
                value: 'Lead',
                count: counts.Lead,
                cssClass: this.selectedFilter === 'Lead' ? 'pill-active' : 'pill-inactive'
            },
            {
                label: 'Casos',
                value: 'Case',
                count: counts.Case,
                cssClass: this.selectedFilter === 'Case' ? 'pill-active' : 'pill-inactive'
            },
            {
                label: 'Solicitudes',
                value: 'ResidentialLoanApplication',
                count: counts.ResidentialLoanApplication,
                cssClass: this.selectedFilter === 'ResidentialLoanApplication' ? 'pill-active' : 'pill-inactive'
            },
            {
                label: 'Tareas',
                value: 'Task',
                count: counts.Task,
                cssClass: this.selectedFilter === 'Task' ? 'pill-active' : 'pill-inactive'
            },
            {
                label: 'Archivos/Notas',
                value: 'DOCS',
                count: counts.DOCS,
                cssClass: this.selectedFilter === 'DOCS' ? 'pill-active' : 'pill-inactive'
            }
        ];
    }

    get filteredResults() {
        let combined = [];

        if (this.selectedFilter === 'ALL') {
            combined = [
                ...(this.rawResults.accounts || []),
                ...(this.rawResults.leads || []),
                ...(this.rawResults.cases || []),
                ...(this.rawResults.loanApplications || []),
                ...(this.rawResults.tasks || []),
                ...(this.rawResults.files || []),
                ...(this.rawResults.notes || [])
            ];
        } else if (this.selectedFilter === 'Account') {
            combined = this.rawResults.accounts || [];
        } else if (this.selectedFilter === 'Lead') {
            combined = this.rawResults.leads || [];
        } else if (this.selectedFilter === 'Case') {
            combined = this.rawResults.cases || [];
        } else if (this.selectedFilter === 'ResidentialLoanApplication') {
            combined = this.rawResults.loanApplications || [];
        } else if (this.selectedFilter === 'Task') {
            combined = this.rawResults.tasks || [];
        } else if (this.selectedFilter === 'DOCS') {
            combined = [
                ...(this.rawResults.files || []),
                ...(this.rawResults.notes || [])
            ];
        }

        return combined;
    }

    get hasResults() {
        return this.filteredResults && this.filteredResults.length > 0;
    }

    handleRecordClick(event) {
        const recordId = event.currentTarget.dataset.id;
        const sObjectType = event.currentTarget.dataset.object;

        if (!recordId) return;

        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: recordId,
                objectApiName: sObjectType,
                actionName: 'view'
            }
        });
    }
}