#region Configuration

$TenantId = $actionContext.Configuration.tenant_id
$ClientSecret = $actionContext.Configuration.client_secret

$BaseUrl = "https://$TenantId/api/v1/scim/v2"

$PatchSchema = "urn:ietf:params:scim:api:messages:2.0:PatchOp"

$Headers = @{
    "X-Authorization" = $ClientSecret
    "Accept"          = "application/scim+json"
}

#endregion Configuration

#region Functions

function Disable-InformedK12User {
    param (
        [Parameter(Mandatory = $true)]
        [string]$UserId
    )

    # Construct the SCIM PATCH request body
    $Body = @{
        schemas = @(
            $PatchSchema
        )
        Operations = @(
            @{
                op    = "replace"
                path  = "active"
                value = $false
            }
        )
    }

    $JsonBody = $Body | ConvertTo-Json -Depth 10

    $Response = Invoke-RestMethod `
        -Uri "$BaseUrl/Users/$UserId" `
        -Method Patch `
        -Headers $Headers `
        -ContentType "application/scim+json" `
        -Body $JsonBody `
        -TimeoutSec 15 `
        -ErrorAction Stop

    return $Response
}

#endregion Functions

#region Account Enable

$account = $actionContext.Data
$accountReference = $actionContext.References.Account
$auditAction = "DisableAccount"

$outputContext.Success = $false

try {

    # Validate connection configuration
    if ([string]::IsNullOrWhiteSpace($TenantId)) {
        throw "The Informed K12 tenant URL is not configured."
    }

    if ([string]::IsNullOrWhiteSpace($ClientSecret)) {
        throw "The Informed K12 API key is not configured."
    }

    # Validate account reference
    if ([string]::IsNullOrWhiteSpace($accountReference)) {
        throw "The Informed K12 account reference is missing."
    }

    if (-not ($actionContext.DryRun -eq $true)) {

        Write-Information "Disabling Informed K12 account with ID $accountReference"

        $DisabledAccount = Enable-InformedK12User `
            -UserId $accountReference

        $AuditMessage = "Disabled Informed K12 account with ID $accountReference"
    }
    else {
        $AuditMessage = "Would disable Informed K12 account with ID $accountReference"
    }

    # Return account data to HelloID
    $outputContext.PreviousData.Active = $true
    $outputContext.Data.Active = $false

    $outputContext.Success = $true

    $outputContext.AuditLogs.Add([PSCustomObject]@{
        Action  = $auditAction
        Message = $AuditMessage
        IsError = $false
    })
}
catch {

    $ErrorMessage = $_.Exception.Message

    if (![string]::IsNullOrWhiteSpace($_.ErrorDetails.Message)) {
        $ErrorMessage += " - $($_.ErrorDetails.Message)"
    }

    $outputContext.Success = $false

    $outputContext.AuditLogs.Add([PSCustomObject]@{
        Action  = $auditAction
        Message = "Failed to disable Informed K12 account with ID $accountReference. Error: $ErrorMessage"
        IsError = $true
    })

    Write-Warning $ErrorMessage
}

#endregion Account Enable