# Connection configuration
$TenantId = $actionContext.Configuration.tenant_id
$ClientSecret = $actionContext.Configuration.client_secret;
$BaseUrl = "https://$TenantId/api/v1/scim/v2"

# Request headers
$Headers = @{
    "X-Authorization" = $ClientSecret
    "Accept"          = "application/scim+json"
}

# Pagination configuration
$PageSize = 100
$StartIndex = 1

$ExtensionName = "urn:ietf:params:scim:schemas:extension:informedk12:2.0:User"

do {
    $Uri = "$BaseUrl/Users?startIndex=$StartIndex&count=$PageSize"

    try {
        $Response = Invoke-RestMethod `
            -Uri $Uri `
            -Method Get `
            -Headers $Headers `
            -TimeoutSec 3600 `
            -ErrorAction Stop
    }
    catch {
        throw "Failed to retrieve Informed K12 users: $($_.Exception.Message)"
    }

    $Users = @($Response.Resources | Where-Object { $null -ne $_ })

    foreach ($User in $Users) {
        $DisplayName = "$($User.name.givenName) $($User.name.familyName)"
        if ($DisplayName.trim() -eq "") {
            $DisplayName = "No Name"
        }
        Write-Output @{
            DisplayName     = $DisplayName
            AccountReference = $User.id
            UserName          = $User.userName
            Enabled           = $User.active
            Data              = @{
                UserName = $User.userName
                GivenName = $User.name.givenName
                FamilyName = $User.name.familyName
                Active = $User.active
            }
        }
    }

    # Advance to the next page
    $StartIndex += $Users.Count

} while (
    $Users.Count -gt 0 -and
    $StartIndex -le $Response.totalResults
)

Write-Verbose "Account data import completed" -Verbose