# Builds a metadata-format package for UAT with ONLY the Sponsor / Supervisor Change work (View popup + Accept swap),
# spliced into UAT's own current files. Usage:
#   build_uat_ss_package.ps1 -UatDir <retrieved UAT unpackaged dir> -OutDir <dir> -LocalRoot <force-app\main\default>
param([string]$UatDir, [string]$OutDir, [string]$LocalRoot)

$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-Lf([string]$path) { [System.IO.File]::ReadAllText($path).Replace("`r`n", "`n") }
function Write-Like([string]$path, [string]$text, [string]$sameAs) {
    if ([System.IO.File]::ReadAllText($sameAs).Contains("`r`n")) { $text = $text.Replace("`n", "`r`n") }
    [System.IO.File]::WriteAllText($path, $text, $utf8)
}
# $replacement may use $1, $2 ... for the pattern's groups; spliced-in code is passed through Esc so its own '$' stays literal
function Esc([string]$s) { $s.Replace('$', '$$') }
function Replace-Once([string]$text, [string]$pattern, [string]$replacement, [string]$what) {
    $m = [regex]::Matches($text, $pattern)
    if ($m.Count -ne 1) { throw "anchor '$what' matched $($m.Count) times (expected 1)" }
    return $text.Substring(0, $m[0].Index) + $m[0].Result($replacement) + $text.Substring($m[0].Index + $m[0].Length)
}
function Extract([string]$text, [string]$pattern, [string]$what) {
    $m = [regex]::Matches($text, $pattern)
    if ($m.Count -ne 1) { throw "extract '$what' matched $($m.Count) times (expected 1)" }
    return $m[0].Value
}

if (Test-Path $OutDir) { Remove-Item $OutDir -Recurse -Force }
New-Item -ItemType Directory -Force "$OutDir\classes", "$OutDir\lwc\serviceRequestApproval", "$OutDir\lwc\serviceRequestParticipantChangeView" | Out-Null

# ================= Controller =================
$ctrlLocal = Read-Lf "$LocalRoot\classes\ServiceRequestApprovalController.cls"
$ctrlUatPath = "$UatDir\classes\ServiceRequestApprovalController.cls"
$c = Read-Lf $ctrlUatPath

$classesBlock = Esc (Extract $ctrlLocal '(?s)    // Sponsor / Supervisor Change View popup: the request''s new Participant.*?public class ParticipantCard \{.*?\n    \}\n' 'wrapper classes')
$methodsBlock = Esc (Extract $ctrlLocal '(?s)    // Sponsor / Supervisor Change View popup\. The request points at the NEW Participant.*?        return card;\n    \}\n' 'methods')
$acceptBlock  = Esc (Extract $ctrlLocal '(?s)        // Sponsor / Supervisor Change: accepting swaps the old and the new Participant \(PPA\)\..*?(?=\n\n        try \{\n            update toUpdate;)' 'accept block')

# 1. the type constant
$c = Replace-Once $c '(    private static final String HOST_TRANSFER_TYPE = ''Host Institution Transfer \(HIT\)'';\n)' ("`$1    private static final String PARTICIPANT_CHANGE_TYPE = 'Sponsor / Supervisor Change';`n") 'type constant'
# 2. list row fields
$c = Replace-Once $c '(        @AuraEnabled public String supervisorName;\n)' ("`$1        // Sponsor / Supervisor Change: the role, the participant being replaced and the new one (the request's PPA and its Old PPA)`n        @AuraEnabled public String participantRole;`n        @AuraEnabled public String replacedParticipant;`n        @AuraEnabled public String newParticipant;`n") 'RequestRow fields'
# 3. list query
$c = Replace-Once $c '(WOHI_Collaborator_Visit__r\.New_End_Date__c) '' \+\n(\s+)(''FROM Service_Request__c'' \+ whereClause)' ("`$1, ' +`n`$2'Proposal_Participant_Association__r.Roles__c, Proposal_Participant_Association__r.Participant__r.Name, ' +`n`$2'Proposal_Participant_Association__r.Old_PPA__r.Participant__r.Name ' +`n`$2`$3") 'list select'
# 4. list row mapping
$c = Replace-Once $c '(                row\.newEndDate = sr\.WOHI_Collaborator_Visit__r\.New_End_Date__c;\n)(                rows\.add\(row\);)' ("`$1                row.participantRole = sr.Proposal_Participant_Association__r?.Roles__c;`n                row.newParticipant = sr.Proposal_Participant_Association__r?.Participant__r?.Name;`n                row.replacedParticipant = sr.Proposal_Participant_Association__r?.Old_PPA__r?.Participant__r?.Name;`n`$2") 'row mapping'
# 5. wrapper classes after ParticipantInfo
$c = Replace-Once $c '(?s)(    public class ParticipantInfo \{.*?\n    \}\n)' ("`$1`n" + $classesBlock) 'ParticipantInfo class'
# 6. the details method before the HIT popup method
$c = Replace-Once $c '(    // Host Institution Transfer View popup\. The proposed new host is the Host Account)' ($methodsBlock + "`n`$1") 'HIT popup method comment'
# 7. decide(): the request's participant field
$c = Replace-Once $c 'Request_Type__c, Name_of_Proposed_New_Host_institution__c, WOHI_Collaborator_Visit__c' 'Request_Type__c, Name_of_Proposed_New_Host_institution__c, Proposal_Participant_Association__c, WOHI_Collaborator_Visit__c' 'decide select'
# 8. the accept swap, right before the DML block
$c = Replace-Once $c '(\n        try \{\n            update toUpdate;)' ("`n" + $acceptBlock + "`n`$1") 'accept block position'
Write-Like "$OutDir\classes\ServiceRequestApprovalController.cls" $c $ctrlUatPath

# ================= Test =================
$testLocal = Read-Lf "$LocalRoot\classes\ServiceRequestApprovalControllerTest.cls"
$testUatPath = "$UatDir\classes\ServiceRequestApprovalControllerTest.cls"
$t = Read-Lf $testUatPath
$ssTests = Esc (Extract $testLocal '(?s)    // Sponsor / Supervisor Change: the request points at the new PPA, which points at the old PPA it replaces.*?(?=    @isTest\n    static void getServiceRequests_includesClosureDate)' 'SS tests')
$t = Replace-Once $t '(    @isTest\n    static void getServiceRequests_includesClosureDate)' ($ssTests + "`$1") 'closure date test anchor'
Write-Like "$OutDir\classes\ServiceRequestApprovalControllerTest.cls" $t $testUatPath

# ================= LWC: serviceRequestApproval (UAT base + Sponsor / Supervisor only) =================
$lwcUat = "$UatDir\lwc\serviceRequestApproval"
$js = Read-Lf "$lwcUat\serviceRequestApproval.js"
$jsLocal = Read-Lf "$LocalRoot\lwc\serviceRequestApproval\serviceRequestApproval.js"
$tab = Esc (Extract $jsLocal '(?s)    \{\n        key: ''Sponsor / Supervisor Change'',.*?\n    \},\n(?=    \{\n        key: OTHER_TAB)' 'SS tab')
$handlers = Esc (Extract $jsLocal '(?s)    // ---- Sponsor / Supervisor Change View popup ----.*?(?=    // ---- View Details dialog ----)' 'SS handlers')
$js = Replace-Once $js '(    \{\n        key: OTHER_TAB,)' ($tab + "`$1") 'OTHER tab'
$js = Replace-Once $js '(    ''Closure of Grant'',\n    ''Sickness'')\n\];' ("`$1,`n    'Sponsor / Supervisor Change'`n];") 'TYPE_ORDER'
$js = Replace-Once $js '(    // Host Institution Transfer View popup\n    hostTransferRow;\n)' ("`$1`n    // Sponsor / Supervisor Change View popup`n    participantChangeRow;`n") 'state'
$js = Replace-Once $js '(    // ---- documents dialog ----)' ($handlers + "`$1") 'documents dialog'
Write-Like "$OutDir\lwc\serviceRequestApproval\serviceRequestApproval.js" $js "$lwcUat\serviceRequestApproval.js"

$html = Read-Lf "$lwcUat\serviceRequestApproval.html"
$htmlLocal = Read-Lf "$LocalRoot\lwc\serviceRequestApproval\serviceRequestApproval.html"
$popupTag = Esc (Extract $htmlLocal '(?s)    <template lwc:if=\{showParticipantChange\}>.*?</template>\n\n' 'popup tag')
$viewBtn = Esc (Extract $htmlLocal '(?s)                                                    <template lwc:if=\{hasParticipantChangeView\}>.*?                                                    </template>\n' 'view button')
$html = Replace-Once $html '(                                                    <template lwc:if=\{row\.isPending\}>)' ($viewBtn + "`$1") 'action cell pending template'
$html = Replace-Once $html '(    <template lwc:if=\{showHostTransfer\}>)' ($popupTag + "`$1") 'HIT popup tag'
Write-Like "$OutDir\lwc\serviceRequestApproval\serviceRequestApproval.html" $html "$lwcUat\serviceRequestApproval.html"

Copy-Item "$lwcUat\serviceRequestApproval.css" "$OutDir\lwc\serviceRequestApproval\" -Force
Copy-Item "$lwcUat\serviceRequestApproval.js-meta.xml" "$OutDir\lwc\serviceRequestApproval\" -Force

# ================= LWC: the new popup component (as in DBTDEV) =================
Copy-Item "$LocalRoot\lwc\serviceRequestParticipantChangeView\*" "$OutDir\lwc\serviceRequestParticipantChangeView\" -Force

foreach ($n in 'ServiceRequestApprovalController', 'ServiceRequestApprovalControllerTest') { Copy-Item "$UatDir\classes\$n.cls-meta.xml" "$OutDir\classes\" -Force }

$pkg = @"
<?xml version="1.0" encoding="UTF-8"?>
<Package xmlns="http://soap.sforce.com/2006/04/metadata">
    <types>
        <members>ServiceRequestApprovalController</members>
        <members>ServiceRequestApprovalControllerTest</members>
        <name>ApexClass</name>
    </types>
    <types>
        <members>serviceRequestApproval</members>
        <members>serviceRequestParticipantChangeView</members>
        <name>LightningComponentBundle</name>
    </types>
    <version>66.0</version>
</Package>
"@
[System.IO.File]::WriteAllText("$OutDir\package.xml", $pkg, $utf8)
Write-Output "Package built in $OutDir"
