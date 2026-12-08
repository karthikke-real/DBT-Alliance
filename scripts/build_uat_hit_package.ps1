# Builds a metadata-format package for UAT with ONLY the Host Institution Transfer work (View popup + new Accept logic),
# spliced into UAT's own current files. Usage: build_uat_hit_package.ps1 -UatDir <retrieved UAT unpackaged dir> -OutDir <dir>
param([string]$UatDir, [string]$OutDir, [string]$LocalRoot = 'force-app\main\default')

$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-Lf([string]$path) { [System.IO.File]::ReadAllText($path).Replace("`r`n", "`n") }
function Write-Like([string]$path, [string]$text, [string]$sameAs) {
    $crlf = [System.IO.File]::ReadAllText($sameAs).Contains("`r`n")
    if ($crlf) { $text = $text.Replace("`n", "`r`n") }
    [System.IO.File]::WriteAllText($path, $text, $utf8)
}
# $replacement may use $1, $2 ... for the pattern's groups; spliced-in code is passed through Esc so its own '$' stays literal
function Esc([string]$s) { $s.Replace('$', '$$') }
function Replace-Once([string]$text, [string]$pattern, [string]$replacement, [string]$what) {
    $m = [regex]::Matches($text, $pattern)
    if ($m.Count -ne 1) { throw "anchor '$what' matched $($m.Count) times (expected 1)" }
    $result = $m[0].Result($replacement)
    return $text.Substring(0, $m[0].Index) + $result + $text.Substring($m[0].Index + $m[0].Length)
}
function Extract([string]$text, [string]$pattern, [string]$what) {
    $m = [regex]::Matches($text, $pattern)
    if ($m.Count -ne 1) { throw "extract '$what' matched $($m.Count) times (expected 1)" }
    return $m[0].Value
}

if (Test-Path $OutDir) { Remove-Item $OutDir -Recurse -Force }
New-Item -ItemType Directory -Force "$OutDir\classes", "$OutDir\lwc\serviceRequestApproval", "$OutDir\lwc\serviceRequestHostTransferView" | Out-Null

# ================= Controller =================
$ctrlLocal = Read-Lf "$LocalRoot\classes\ServiceRequestApprovalController.cls"
$ctrlUatPath = "$UatDir\classes\ServiceRequestApprovalController.cls"
$c = Read-Lf $ctrlUatPath

$classesBlock = Esc (Extract $ctrlLocal '(?s)    // Host Institution Transfer View popup: the proposed new host.*?public class ParticipantInfo \{.*?\n    \}\n' 'wrapper classes')
$methodBlock  = Esc (Extract $ctrlLocal '(?s)    // Host Institution Transfer View popup\. The proposed new host is the Host Account.*?\n        return result;\n    \}\n' 'getHostTransferDetails')
$helperBlock  = Esc (Extract $ctrlLocal '(?s)    // Host Institution Transfer: the new AHA of the request''s proposal.*?\n    \}\n\n(?=    private static void decideRequest)' 'findNewHostForTransfer')
$acceptBlock  = Esc (Extract $ctrlLocal '(?s)        // Host Institution Transfer: accepting swaps the old Host \(AHA\).*?(?=\n\n        try \{\n            update toUpdate;)' 'accept block')

# 1. DocumentRow.title + the wrapper classes after it
$c = Replace-Once $c '(?s)(    public class DocumentRow \{.*?        @AuraEnabled public String url;\n)(    \}\n)' ("`$1        // Title__c of the User Document: the question of the form it was uploaded against (Host Institution Transfer popup)`n        @AuraEnabled public String title;`n`$2`n" + $classesBlock) 'DocumentRow'
# 2. getDocuments sets the title
$c = Replace-Once $c '(                row\.uploadStatus = d\.Upload_Status__c;\n)' ("`$1                row.title = d.Title__c;`n") 'getDocuments uploadStatus'
# 3. getHostTransferDetails after getDocuments (before the file-name helper's comment)
$c = Replace-Once $c '(    // ''https://bucket\.s3)' ($methodBlock + "`n`$1") 'fileNameFromUrl comment'
# 4. decide(): the request's proposed new host name
$c = Replace-Once $c 'Request_Type__c, WOHI_Collaborator_Visit__c, WOHI_Collaboration__c, WOHI_Collaboration__r\.Change_Request__c,' 'Request_Type__c, Name_of_Proposed_New_Host_institution__c, WOHI_Collaborator_Visit__c, WOHI_Collaboration__c, WOHI_Collaboration__r.Change_Request__c,' 'decide select'
# 5. helper before decide() (UAT has no decideRequest wrapper: its decide() holds the logic)
$c = Replace-Once $c '(    // decision: ''Accept'' or ''Reject'' \(the Status__c picklist values\))' ($helperBlock + "`$1") 'decide comment'
# 6. the accept block
$c = Replace-Once $c '(?s)        // Host Institution Transfer: accepting swaps the proposal''s Host \(AHA\) and Participants \(PPA\)\..*?(?=\n\n        try \{\n            update toUpdate;)' $acceptBlock 'UAT accept block'
Write-Like "$OutDir\classes\ServiceRequestApprovalController.cls" $c $ctrlUatPath

# ================= Test =================
$testLocal = Read-Lf "$LocalRoot\classes\ServiceRequestApprovalControllerTest.cls"
$testUatPath = "$UatDir\classes\ServiceRequestApprovalControllerTest.cls"
$t = Read-Lf $testUatPath
$helperTest = Esc (Extract $testLocal '(?s)    // Host Institution Transfer on a proposal with its current Host.*?        return sr;\n    \}\n' 'hostTransferRequest helper')
$acceptTests = Esc (Extract $testLocal '(?s)    // The Accept is refused \(AuraHandledException.*?(?=    @isTest\n    static void decide_rejectHostTransferLeavesHostAndParticipantUntouched)' 'HIT accept tests')
$popupTests = Esc (Extract $testLocal '(?s)    @isTest\n    static void getHostTransferDetails_returnsNewHostParticipantsAndDocuments.*?(?=    @isTest\n    static void getServiceRequests_includesClosureDate)' 'popup tests')
$t = Replace-Once $t '(?s)    // Host Institution Transfer on a proposal with its current Host.*?        return sr;\n    \}\n' $helperTest 'UAT hostTransferRequest helper'
$t = Replace-Once $t '(    @isTest\n    static void decide_rejectHostTransferLeavesHostAndParticipantUntouched)' ($acceptTests + "`$1") 'reject test anchor'
$t = Replace-Once $t '(    @isTest\n    static void getServiceRequests_includesClosureDate)' ($popupTests + "`$1") 'closure date test anchor'
Write-Like "$OutDir\classes\ServiceRequestApprovalControllerTest.cls" $t $testUatPath

# ================= LWC: serviceRequestApproval (UAT base + HIT only) =================
$lwcUat = "$UatDir\lwc\serviceRequestApproval"
$js = Read-Lf "$lwcUat\serviceRequestApproval.js"
$jsLocal = Read-Lf "$LocalRoot\lwc\serviceRequestApproval\serviceRequestApproval.js"
$handlers = Esc (Extract $jsLocal '(?s)    // ---- Host Institution Transfer View popup ----.*?(?=    // ---- View Details dialog ----)' 'JS handlers')
$js = Replace-Once $js '(        title: ''Host Institution Transfer \(HIT\)'',\n        documents: true,\n)' ("`$1        // a View button in the Action column opens the whole request (new host, participants, documents) in a popup`n        hostTransferView: true,`n") 'HIT tab'
$js = Replace-Once $js '(    // documents dialog\n    docsRow;)' ("    // Host Institution Transfer View popup`n    hostTransferRow;`n`n`$1") 'state'
$js = Replace-Once $js '(    // ---- documents dialog ----)' ($handlers + "`$1") 'documents dialog'
Write-Like "$OutDir\lwc\serviceRequestApproval\serviceRequestApproval.js" $js "$lwcUat\serviceRequestApproval.js"

$html = Read-Lf "$lwcUat\serviceRequestApproval.html"
$htmlLocal = Read-Lf "$LocalRoot\lwc\serviceRequestApproval\serviceRequestApproval.html"
$popupTag = Esc (Extract $htmlLocal '(?s)    <template lwc:if=\{showHostTransfer\}>.*?</template>\n\n' 'popup tag')
$viewBtn = @"
                                                    <template lwc:if={hasHostTransferView}>
                                                        <button type="button" class="sra-btn sra-btn_view" data-id={row.id}
                                                            title="View Details" onclick={handleViewHostTransfer}>
                                                            <span>View</span>
                                                            <lightning-icon icon-name="utility:preview" size="xx-small"
                                                                class="sra-btn-icon"></lightning-icon>
                                                        </button>
                                                    </template>

"@
# the action div now always renders (like in DBTDEV) so the View button shows on rows that are no longer pending too
$html = Replace-Once $html '(?s)(                                            <td class="sra-td sra-td_action">\n)                                                <template lwc:if=\{row\.isPending\}>\n                                                    <div class="sra-action-cell">\n(.*?)                                                    </div>\n                                                </template>\n(                                            </td>)' ("`$1                                                <div class=`"sra-action-cell`">`n" + (Esc $viewBtn.Replace("`r`n", "`n")) + "                                                    <template lwc:if={row.isPending}>`n`$2                                                    </template>`n                                                </div>`n`$3") 'action cell'
$html = Replace-Once $html '(    <template lwc:if=\{showDocuments\}>)' ($popupTag + "`$1") 'documents dialog tag'
Write-Like "$OutDir\lwc\serviceRequestApproval\serviceRequestApproval.html" $html "$lwcUat\serviceRequestApproval.html"

Copy-Item "$lwcUat\serviceRequestApproval.css" "$OutDir\lwc\serviceRequestApproval\" -Force
Copy-Item "$lwcUat\serviceRequestApproval.js-meta.xml" "$OutDir\lwc\serviceRequestApproval\" -Force

# ================= LWC: the new popup component (as in DBTDEV) =================
Copy-Item "$LocalRoot\lwc\serviceRequestHostTransferView\*" "$OutDir\lwc\serviceRequestHostTransferView\" -Force

# class meta files from UAT
foreach ($n in 'ServiceRequestApprovalController', 'ServiceRequestApprovalControllerTest') { Copy-Item "$UatDir\classes\$n.cls-meta.xml" "$OutDir\classes\" -Force }

# package.xml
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
        <members>serviceRequestHostTransferView</members>
        <name>LightningComponentBundle</name>
    </types>
    <version>66.0</version>
</Package>
"@
[System.IO.File]::WriteAllText("$OutDir\package.xml", $pkg, $utf8)
Write-Output "Package built in $OutDir"
