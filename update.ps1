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

function Get-InformedK12User {
    param (
        [Parameter(Mandatory = $true)]
        [string]$UserId
    )

    $Response = Invoke-RestMethod `
        -Uri "$BaseUrl/Users/$UserId" `
        -Method Get `
        -Headers $Headers `
        -TimeoutSec 10 `
        -ErrorAction Stop

    return $Response
}

function Update-InformedK12User {
    param (
        [Parameter(Mandatory = $true)]
        [string]$UserId,

        [Parameter(Mandatory = $true)]
        $Account
    )

    # Construct the SCIM PATCH request body
    $Body = @{
        schemas = @(
            $PatchSchema
        )
        Operations = @(
            @{
                op    = "replace"
                path  = "name.givenName"
                value = $Account.GivenName
            }
            @{
                op    = "replace"
                path  = "name.familyName"
                value = $Account.FamilyName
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

#region Account Update

$account = $actionContext.Data
$accountReference = $actionContext.References.Account
$auditAction = "UpdateAccount"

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

    # Validate required account properties
    if ([string]::IsNullOrWhiteSpace($account.GivenName)) {
        throw "Person does not have a given name."
    }

    if ([string]::IsNullOrWhiteSpace($account.FamilyName)) {
        throw "Person does not have a family name."
    }

    # Retrieve the existing account
    Write-Information "Retrieving Informed K12 account with ID $accountReference"

    $ExistingAccount = Get-InformedK12User `
        -UserId $accountReference

    # Store previous account values
    $outputContext.PreviousData.GivenName = $ExistingAccount.name.givenName
    $outputContext.PreviousData.FamilyName = $ExistingAccount.name.familyName

    # Identify changed attributes
    $Changes = @()

    if ($ExistingAccount.name.givenName -cne $account.GivenName) {
        $Changes += "GivenName"
    }

    if ($ExistingAccount.name.familyName -cne $account.FamilyName) {
        $Changes += "FamilyName"
    }

    # Update the account if changes are detected
    if ($Changes.Count -gt 0) {

        $ChangedFields = $Changes -join ", "

        if (-not ($actionContext.DryRun -eq $true)) {

            Write-Information "Updating Informed K12 account with ID $accountReference"

            $UpdatedAccount = Update-InformedK12User `
                -UserId $accountReference `
                -Account $account

            $AuditMessage = "Updated Informed K12 account $($ExistingAccount.userName). Changed fields: $ChangedFields"
        }
        else {
            $AuditMessage = "Would update Informed K12 account $($ExistingAccount.userName). Changed fields: $ChangedFields"
        }
    }
    else {
        $AuditMessage = "No changes required for Informed K12 account $($ExistingAccount.userName)"
    }

    # Return account data to HelloID
    $outputContext.Data.GivenName = $account.GivenName
    $outputContext.Data.FamilyName = $account.FamilyName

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
        Message = "Failed to update Informed K12 account with ID $accountReference. Error: $ErrorMessage"
        IsError = $true
    })

    Write-Warning $ErrorMessage
}

#endregion Account Update