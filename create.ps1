#region Configuration

$TenantId = $actionContext.Configuration.tenant_id
$ClientSecret = $actionContext.Configuration.client_secret

$BaseUrl = "https://$TenantId/api/v1/scim/v2"

$CoreSchema = "urn:ietf:params:scim:schemas:core:2.0:User"
$ExtensionSchema = "urn:ietf:params:scim:schemas:extension:informedk12:2.0:User"

$Headers = @{
    "X-Authorization" = $ClientSecret
    "Accept"          = "application/scim+json"
}

#endregion Configuration

#region Functions

function Get-InformedK12User {
    param (
        [Parameter(Mandatory = $true)]
        [string]$UserName
    )

    $Filter = 'userName eq "{0}"' -f $UserName
    $EncodedFilter = [System.Uri]::EscapeDataString($Filter)

    $Uri = "$BaseUrl/Users?filter=$EncodedFilter"

    $Response = Invoke-RestMethod `
        -Uri $Uri `
        -Method Get `
        -Headers $Headers `
        -TimeoutSec 10 `
        -ErrorAction Stop

    return $Response.Resources
}

function New-InformedK12User {
    param (
        [Parameter(Mandatory = $true)]
        $Account
    )

    # Construct the SCIM request body
    $Body = @{
        schemas = @(
            $CoreSchema
            #$ExtensionSchema
        )
        userName = $Account.UserName
        active = $true
        name = @{
            givenName  = $Account.GivenName
            familyName = $Account.FamilyName
        }
    }

    $JsonBody = $Body | ConvertTo-Json -Depth 10

    $Response = Invoke-RestMethod `
        -Uri "$BaseUrl/Users" `
        -Method Post `
        -Headers $Headers `
        -ContentType "application/scim+json" `
        -Body $JsonBody `
        -TimeoutSec 15 `
        -ErrorAction Stop

    return $Response
}

#endregion Functions

#region Account Creation

$account = $actionContext.Data
$correlatedAccount = $null
$auditAction = "CreateAccount"

$outputContext.Success = $false
$outputContext.AccountCorrelated = $false

try {

    # Validate connection configuration
    if ([string]::IsNullOrWhiteSpace($TenantId)) {
        throw "The Informed K12 tenant URL is not configured."
    }

    if ([string]::IsNullOrWhiteSpace($ClientSecret)) {
        throw "The Informed K12 API key is not configured."
    }

    # Check if account correlation is enabled
    if ($actionContext.CorrelationConfiguration.Enabled) {

        $auditAction = "CorrelateAccount"

        $correlationField = $actionContext.CorrelationConfiguration.accountField
        $correlationValue = $actionContext.CorrelationConfiguration.accountFieldValue

        if ([string]::IsNullOrWhiteSpace($correlationField) -or
            [string]::IsNullOrWhiteSpace($correlationValue)) {

            throw "Correlation is enabled but not configured correctly."
        }

        Write-Information "Searching for account with username $correlationValue"

        $correlationResults = @(
            Get-InformedK12User -UserName $correlationValue |
                Where-Object { $null -ne $_ }
        )

        if ($correlationResults.Count -gt 1) {
            throw "Multiple accounts found for correlation value $correlationValue."
        }

        if ($correlationResults.Count -eq 1) {
            $correlatedAccount = $correlationResults[0]
            write-information "Account correlated"
        }

        # Correlate the existing account
        if ($null -ne $correlatedAccount) {

            if ([string]::IsNullOrWhiteSpace($correlatedAccount.id)) {
                throw "The correlated account does not contain a user ID."
            }

            $outputContext.AccountReference = [string]$correlatedAccount.id

            $outputContext.Data.UserName = $correlatedAccount.userName
            $outputContext.Data.GivenName = $correlatedAccount.name.givenName
            $outputContext.Data.FamilyName = $correlatedAccount.name.familyName
            $outputContext.Data.Active = $correlatedAccount.active

            $outputContext.AuditLogs.Add([PSCustomObject]@{
                Action  = "CorrelateAccount"
                Message = "Correlated account with username $($correlatedAccount.userName) and ID $($correlatedAccount.id)"
                IsError = $false
            })

            $outputContext.Success = $true
            $outputContext.AccountCorrelated = $true
        }
    }

    # Create a new account if no account was correlated
    if (!$outputContext.AccountCorrelated) {
        write-information "No existing account found. Creating a new one."
        $auditAction = "CreateAccount"

        # Validate required account properties
        if ([string]::IsNullOrWhiteSpace($account.UserName)) {
            throw "Person does not have a username."
        }

        if ([string]::IsNullOrWhiteSpace($account.GivenName)) {
            throw "Person does not have a given name."
        }

        if ([string]::IsNullOrWhiteSpace($account.FamilyName)) {
            throw "Person does not have a family name."
        }

        # Validate email address
        if ($account.UserName -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
            throw "The username $($account.UserName) is not a valid email address."
        }

        if (-not ($actionContext.DryRun -eq $true)) {

            Write-Information "Creating Informed K12 account $($account.UserName)"

            $CreatedAccount = New-InformedK12User -Account $account

            if ([string]::IsNullOrWhiteSpace($CreatedAccount.id)) {
                throw "The API did not return a user ID for the created account."
            }

            # Store the ID assigned by Informed K12
            $outputContext.AccountReference = [string]$CreatedAccount.id
            $outputContext.Data.ExternalId = [string]$CreatedAccount.id

            $AuditMessage = "Created Informed K12 account with username $($account.UserName) and ID $($CreatedAccount.id)"
        }
        else {
            $AuditMessage = "Would create Informed K12 account with username $($account.UserName)"
        }

        # Return account data to HelloID
        $outputContext.Data.UserName = $account.UserName
        $outputContext.Data.GivenName = $account.GivenName
        $outputContext.Data.FamilyName = $account.FamilyName
        $outputContext.Data.Active = $false

        $outputContext.Success = $true

        $outputContext.AuditLogs.Add([PSCustomObject]@{
            Action  = "CreateAccount"
            Message = $AuditMessage
            IsError = $false
        })
    }
}
catch {

    $ErrorMessage = $_.Exception.Message

    if (![string]::IsNullOrWhiteSpace($_.ErrorDetails.Message)) {
        $ErrorMessage += " - $($_.ErrorDetails.Message)"
    }

    $outputContext.Success = $false

    $outputContext.AuditLogs.Add([PSCustomObject]@{
        Action  = $auditAction
        Message = "Failed to process Informed K12 account $($account.UserName). Error: $ErrorMessage"
        IsError = $true
    })

    Write-Warning $ErrorMessage
}

#endregion Account Creation