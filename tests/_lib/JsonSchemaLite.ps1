#Requires -Version 5.1
<#
.SYNOPSIS
    Minimal JSON Schema (draft-07 subset) validator for the Akari test suite.

.DESCRIPTION
    Dot-source this file and call Test-AkariJsonSchema. Works on the objects
    produced by ConvertFrom-Json in Windows PowerShell 5.1 (PSCustomObject,
    Object[], String, Boolean, Int32/Int64/Decimal/Double, $null) and also on
    hashtables / lists built in memory.

    Supported keywords:
      type (string or array), enum, const,
      minimum, maximum, exclusiveMinimum, exclusiveMaximum,
      minLength, maxLength, pattern,
      items (schema or tuple), minItems, maxItems, uniqueItems, contains,
      required, properties, patternProperties, additionalProperties,
      propertyNames, minProperties, maxProperties,
      allOf, anyOf, oneOf, not, if / then / else,
      $ref to the same document ('#', '#/definitions/x', any JSON pointer),
      boolean schemas (true / false).
    Every other keyword (title, description, default, format, $id, ...) is
    ignored, as draft-07 allows.

    Errors are returned as objects with Path (JSON path such as
    $.tweaks[3].registry[0].path), Keyword and Message.

.EXAMPLE
    . .\tests\_lib\JsonSchemaLite.ps1
    $data   = Read-AkariTestJson -Path .\config\tweaks.json
    $schema = Read-AkariTestJson -Path .\config\schema\tweaks.schema.json
    Test-AkariJsonSchema -Json $data -Schema $schema | Format-AkariSchemaError
#>

Set-StrictMode -Version Latest

function Read-AkariTestJson {
    <#
    .SYNOPSIS
        Reads a UTF-8 JSON file and returns the parsed object (not enumerated).
    .PARAMETER Path
        Path of the JSON file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )
    $text = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    $parsed = ConvertFrom-Json -InputObject $text
    return , $parsed
}

function Get-AkariJsonKind {
    <#
    .SYNOPSIS
        Returns the JSON kind of a value: null, boolean, integer, number, string, array or object.
    .PARAMETER Value
        Any value produced by ConvertFrom-Json (or an equivalent in-memory value).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [object]$Value
    )
    if ($null -eq $Value) { return 'null' }
    if ($Value -is [bool]) { return 'boolean' }
    if ($Value -is [string] -or $Value -is [char] -or $Value -is [datetime]) { return 'string' }
    if ($Value -is [byte] -or $Value -is [sbyte] -or $Value -is [int16] -or $Value -is [uint16] -or
        $Value -is [int32] -or $Value -is [uint32] -or $Value -is [int64] -or $Value -is [uint64]) {
        return 'integer'
    }
    if ($Value -is [decimal]) {
        if ([decimal]::Truncate($Value) -eq $Value) { return 'integer' }
        return 'number'
    }
    if ($Value -is [double] -or $Value -is [single]) {
        $d = [double]$Value
        if ([math]::Abs($d) -lt 1e15 -and [math]::Truncate($d) -eq $d) { return 'integer' }
        return 'number'
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) { return 'object' }
    if ($Value -is [System.Collections.IDictionary]) { return 'object' }
    if ($Value -is [System.Collections.IList]) { return 'array' }
    return 'unknown'
}

function Get-AkariJsonMember {
    <#
    .SYNOPSIS
        Returns the members of a JSON object as a list of @{ Name; Value } (in document order).
    .PARAMETER Object
        A PSCustomObject or an IDictionary.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Object
    )
    $list = New-Object System.Collections.Generic.List[object]
    if ($null -eq $Object) { return , $list }
    if ($Object -is [System.Collections.IDictionary]) {
        foreach ($k in $Object.Keys) { $list.Add([pscustomobject]@{ Name = [string]$k; Value = $Object[$k] }) }
    } else {
        foreach ($p in $Object.PSObject.Properties) {
            if ($p.MemberType -eq 'NoteProperty') { $list.Add([pscustomobject]@{ Name = $p.Name; Value = $p.Value }) }
        }
    }
    return , $list
}

function Get-AkariJsonMemberName {
    <#
    .SYNOPSIS
        Writes the member names of a JSON object to the pipeline, in document order.
    .PARAMETER Object
        A PSCustomObject or an IDictionary.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Object
    )
    foreach ($m in (Get-AkariJsonMember -Object $Object)) { Write-Output $m.Name }
}

function Test-AkariJsonHasMember {
    <#
    .SYNOPSIS
        True when a JSON object (PSCustomObject or IDictionary) has the member Name.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Object,

        [Parameter(Mandatory)]
        [string]$Name
    )
    if ($null -eq $Object) { return $false }
    if ($Object -is [System.Collections.IDictionary]) { return $Object.Contains($Name) }
    if ($Object -is [System.Management.Automation.PSCustomObject]) {
        $p = $Object.PSObject.Properties[$Name]
        return ($null -ne $p -and $p.MemberType -eq 'NoteProperty')
    }
    return $false
}

function Get-AkariJsonMemberValue {
    <#
    .SYNOPSIS
        Returns the value of the member Name of a JSON object, or $null. Arrays are not enumerated.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Object,

        [Parameter(Mandatory)]
        [string]$Name
    )
    if (-not (Test-AkariJsonHasMember -Object $Object -Name $Name)) { return $null }
    if ($Object -is [System.Collections.IDictionary]) { $v = $Object[$Name] } else { $v = $Object.PSObject.Properties[$Name].Value }
    return , $v
}

function ConvertTo-AkariJsonCanonical {
    <#
    .SYNOPSIS
        Canonical text of a JSON value (object keys sorted, numbers normalized). Used for equality.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [object]$Value
    )
    $kind = Get-AkariJsonKind -Value $Value
    switch ($kind) {
        'null' { return 'null' }
        'boolean' { if ($Value) { return 'true' } else { return 'false' } }
        'integer' { return ([decimal]$Value).ToString('0', [System.Globalization.CultureInfo]::InvariantCulture) }
        'number' { return ([double]$Value).ToString('R', [System.Globalization.CultureInfo]::InvariantCulture) }
        'string' { return ('"' + ([string]$Value).Replace('\', '\\').Replace('"', '\"') + '"') }
        'array' {
            $parts = foreach ($i in $Value) { ConvertTo-AkariJsonCanonical -Value $i }
            return ('[' + (@($parts) -join ',') + ']')
        }
        'object' {
            $members = Get-AkariJsonMember -Object $Value
            $sorted = @($members | Sort-Object -Property Name -CaseSensitive)
            $parts = foreach ($m in $sorted) { '"' + $m.Name + '":' + (ConvertTo-AkariJsonCanonical -Value $m.Value) }
            return ('{' + (@($parts) -join ',') + '}')
        }
        default { return ('?' + [string]$Value) }
    }
}

function Test-AkariJsonEqual {
    <#
    .SYNOPSIS
        Deep equality of two JSON values (1 equals 1.0; strings are case-sensitive).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [object]$Left,

        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [object]$Right
    )
    return ((ConvertTo-AkariJsonCanonical -Value $Left) -ceq (ConvertTo-AkariJsonCanonical -Value $Right))
}

function Join-AkariJsonPath {
    <#
    .SYNOPSIS
        Appends a property name or an array index to a JSON path.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [string]$Property,

        [int]$Index = -1
    )
    if ($Index -ge 0) { return ('{0}[{1}]' -f $Path, $Index) }
    if ($Property -match '^[A-Za-z_$][A-Za-z0-9_$]*$') { return ('{0}.{1}' -f $Path, $Property) }
    return ("{0}['{1}']" -f $Path, $Property.Replace("'", "\'"))
}

function Add-AkariSchemaError {
    <#
    .SYNOPSIS
        Adds one validation error to the error list.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[object]]$Errors,

        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Keyword,

        [Parameter(Mandatory)]
        [string]$Message
    )
    $Errors.Add([pscustomobject]@{ Path = $Path; Keyword = $Keyword; Message = $Message })
}

function Resolve-AkariSchemaRef {
    <#
    .SYNOPSIS
        Resolves a local $ref ('#' or '#/a/b') against the root schema. Returns @{ Found; Schema }.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Ref,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Root
    )
    if (-not $Ref.StartsWith('#')) { return [pscustomobject]@{ Found = $false; Schema = $null } }
    $pointer = $Ref.Substring(1)
    $node = $Root
    if ($pointer.Length -gt 0) {
        if (-not $pointer.StartsWith('/')) { return [pscustomobject]@{ Found = $false; Schema = $null } }
        foreach ($rawToken in $pointer.Substring(1).Split('/')) {
            $token = [System.Uri]::UnescapeDataString($rawToken).Replace('~1', '/').Replace('~0', '~')
            $kind = Get-AkariJsonKind -Value $node
            if ($kind -eq 'object') {
                if (-not (Test-AkariJsonHasMember -Object $node -Name $token)) { return [pscustomobject]@{ Found = $false; Schema = $null } }
                $node = Get-AkariJsonMemberValue -Object $node -Name $token
            } elseif ($kind -eq 'array') {
                $i = 0
                if (-not [int]::TryParse($token, [ref]$i) -or $i -lt 0 -or $i -ge $node.Count) { return [pscustomobject]@{ Found = $false; Schema = $null } }
                $node = $node[$i]
            } else {
                return [pscustomobject]@{ Found = $false; Schema = $null }
            }
        }
    }
    return [pscustomobject]@{ Found = $true; Schema = $node }
}

function Get-AkariSchemaNodeError {
    <#
    .SYNOPSIS
        Validates Value against Schema into a private list and returns that list.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [object]$Value,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Schema,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Root,

        [Parameter(Mandatory)]
        [string]$Path
    )
    $sub = New-Object System.Collections.Generic.List[object]
    Test-AkariSchemaNode -Value $Value -Schema $Schema -Root $Root -Path $Path -Errors $sub
    return , $sub
}

function Test-AkariSchemaNode {
    <#
    .SYNOPSIS
        Recursive core of the validator. Adds errors to -Errors.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [object]$Value,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Schema,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Root,

        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.List[object]]$Errors
    )

    if ($null -eq $Schema) { return }
    if ($Schema -is [bool]) {
        if (-not $Schema) { Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'false' -Message 'is not allowed here' }
        return
    }
    if ((Get-AkariJsonKind -Value $Schema) -ne 'object') {
        Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'schema' -Message 'schema is not an object or boolean'
        return
    }

    # $ref: siblings are ignored in draft-07
    if (Test-AkariJsonHasMember -Object $Schema -Name '$ref') {
        $ref = [string](Get-AkariJsonMemberValue -Object $Schema -Name '$ref')
        $resolved = Resolve-AkariSchemaRef -Ref $ref -Root $Root
        if (-not $resolved.Found) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword '$ref' -Message ("cannot resolve '{0}'" -f $ref)
            return
        }
        Test-AkariSchemaNode -Value $Value -Schema $resolved.Schema -Root $Root -Path $Path -Errors $Errors
        return
    }

    $kind = Get-AkariJsonKind -Value $Value
    $has = @{}
    foreach ($m in (Get-AkariJsonMember -Object $Schema)) { $has[$m.Name] = $m.Value }

    # ---- type
    if ($has.ContainsKey('type')) {
        $types = @($has['type'])
        $ok = $false
        foreach ($t in $types) {
            if ($t -eq $kind) { $ok = $true }
            elseif ($t -eq 'number' -and $kind -eq 'integer') { $ok = $true }
        }
        if (-not $ok) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'type' -Message ("expected {0}, got {1}" -f ($types -join '|'), $kind)
        }
    }

    # ---- enum / const
    if ($has.ContainsKey('enum')) {
        $found = $false
        foreach ($candidate in @($has['enum'])) {
            if (Test-AkariJsonEqual -Left $Value -Right $candidate) { $found = $true; break }
        }
        if (-not $found) {
            $allowed = @($has['enum'] | ForEach-Object { ConvertTo-AkariJsonCanonical -Value $_ }) -join ', '
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'enum' -Message ("value {0} is not one of [{1}]" -f (ConvertTo-AkariJsonCanonical -Value $Value), $allowed)
        }
    }
    if ($has.ContainsKey('const')) {
        if (-not (Test-AkariJsonEqual -Left $Value -Right $has['const'])) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'const' -Message ("value {0} must be {1}" -f (ConvertTo-AkariJsonCanonical -Value $Value), (ConvertTo-AkariJsonCanonical -Value $has['const']))
        }
    }

    # ---- numbers
    if ($kind -eq 'integer' -or $kind -eq 'number') {
        $n = [double]$Value
        if ($has.ContainsKey('minimum') -and $n -lt [double]$has['minimum']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'minimum' -Message ("{0} is less than {1}" -f $Value, $has['minimum'])
        }
        if ($has.ContainsKey('maximum') -and $n -gt [double]$has['maximum']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'maximum' -Message ("{0} is greater than {1}" -f $Value, $has['maximum'])
        }
        if ($has.ContainsKey('exclusiveMinimum') -and $n -le [double]$has['exclusiveMinimum']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'exclusiveMinimum' -Message ("{0} must be greater than {1}" -f $Value, $has['exclusiveMinimum'])
        }
        if ($has.ContainsKey('exclusiveMaximum') -and $n -ge [double]$has['exclusiveMaximum']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'exclusiveMaximum' -Message ("{0} must be less than {1}" -f $Value, $has['exclusiveMaximum'])
        }
    }

    # ---- strings
    if ($kind -eq 'string') {
        $s = [string]$Value
        if ($has.ContainsKey('minLength') -and $s.Length -lt [int]$has['minLength']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'minLength' -Message ("length {0} is less than {1}" -f $s.Length, $has['minLength'])
        }
        if ($has.ContainsKey('maxLength') -and $s.Length -gt [int]$has['maxLength']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'maxLength' -Message ("length {0} is greater than {1}" -f $s.Length, $has['maxLength'])
        }
        if ($has.ContainsKey('pattern') -and -not [regex]::IsMatch($s, [string]$has['pattern'])) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'pattern' -Message ("'{0}' does not match /{1}/" -f $s, $has['pattern'])
        }
    }

    # ---- arrays
    if ($kind -eq 'array') {
        $count = $Value.Count
        if ($has.ContainsKey('minItems') -and $count -lt [int]$has['minItems']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'minItems' -Message ("{0} item(s), minimum is {1}" -f $count, $has['minItems'])
        }
        if ($has.ContainsKey('maxItems') -and $count -gt [int]$has['maxItems']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'maxItems' -Message ("{0} item(s), maximum is {1}" -f $count, $has['maxItems'])
        }
        if ($has.ContainsKey('uniqueItems') -and $has['uniqueItems'] -eq $true) {
            $seen = @{}
            for ($i = 0; $i -lt $count; $i++) {
                $key = ConvertTo-AkariJsonCanonical -Value $Value[$i]
                if ($seen.ContainsKey($key)) {
                    Add-AkariSchemaError -Errors $Errors -Path (Join-AkariJsonPath -Path $Path -Index $i) -Keyword 'uniqueItems' -Message ("duplicate of item [{0}]: {1}" -f $seen[$key], $key)
                } else {
                    $seen[$key] = $i
                }
            }
        }
        if ($has.ContainsKey('items')) {
            $itemsSchema = $has['items']
            if ((Get-AkariJsonKind -Value $itemsSchema) -eq 'array') {
                for ($i = 0; $i -lt [math]::Min($count, $itemsSchema.Count); $i++) {
                    Test-AkariSchemaNode -Value $Value[$i] -Schema $itemsSchema[$i] -Root $Root -Path (Join-AkariJsonPath -Path $Path -Index $i) -Errors $Errors
                }
            } else {
                for ($i = 0; $i -lt $count; $i++) {
                    Test-AkariSchemaNode -Value $Value[$i] -Schema $itemsSchema -Root $Root -Path (Join-AkariJsonPath -Path $Path -Index $i) -Errors $Errors
                }
            }
        }
        if ($has.ContainsKey('contains')) {
            $any = $false
            for ($i = 0; $i -lt $count; $i++) {
                $sub = Get-AkariSchemaNodeError -Value $Value[$i] -Schema $has['contains'] -Root $Root -Path (Join-AkariJsonPath -Path $Path -Index $i)
                if ($sub.Count -eq 0) { $any = $true; break }
            }
            if (-not $any) { Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'contains' -Message 'no item matches the contains schema' }
        }
    }

    # ---- objects
    if ($kind -eq 'object') {
        $members = Get-AkariJsonMember -Object $Value
        $names = @($members | ForEach-Object { $_.Name })
        if ($has.ContainsKey('required')) {
            foreach ($r in @($has['required'])) {
                if ($names -cnotcontains [string]$r) {
                    Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'required' -Message ("missing required property '{0}'" -f $r)
                }
            }
        }
        if ($has.ContainsKey('minProperties') -and $names.Count -lt [int]$has['minProperties']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'minProperties' -Message ("{0} propert(ies), minimum is {1}" -f $names.Count, $has['minProperties'])
        }
        if ($has.ContainsKey('maxProperties') -and $names.Count -gt [int]$has['maxProperties']) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'maxProperties' -Message ("{0} propert(ies), maximum is {1}" -f $names.Count, $has['maxProperties'])
        }

        $props = $null
        if ($has.ContainsKey('properties')) { $props = $has['properties'] }
        $patternProps = @()
        if ($has.ContainsKey('patternProperties')) { $patternProps = @(Get-AkariJsonMember -Object $has['patternProperties']) }

        foreach ($m in $members) {
            $childPath = Join-AkariJsonPath -Path $Path -Property $m.Name
            if ($has.ContainsKey('propertyNames')) {
                $sub = Get-AkariSchemaNodeError -Value $m.Name -Schema $has['propertyNames'] -Root $Root -Path $childPath
                foreach ($e in $sub) {
                    Add-AkariSchemaError -Errors $Errors -Path $childPath -Keyword 'propertyNames' -Message ("invalid property name: {0}" -f $e.Message)
                }
            }
            $matched = $false
            if ($null -ne $props -and (Test-AkariJsonHasMember -Object $props -Name $m.Name)) {
                $matched = $true
                Test-AkariSchemaNode -Value $m.Value -Schema (Get-AkariJsonMemberValue -Object $props -Name $m.Name) -Root $Root -Path $childPath -Errors $Errors
            }
            foreach ($pp in $patternProps) {
                if ([regex]::IsMatch($m.Name, $pp.Name)) {
                    $matched = $true
                    Test-AkariSchemaNode -Value $m.Value -Schema $pp.Value -Root $Root -Path $childPath -Errors $Errors
                }
            }
            if (-not $matched -and $has.ContainsKey('additionalProperties')) {
                $ap = $has['additionalProperties']
                if ($ap -is [bool]) {
                    if (-not $ap) {
                        Add-AkariSchemaError -Errors $Errors -Path $childPath -Keyword 'additionalProperties' -Message ("property '{0}' is not allowed" -f $m.Name)
                    }
                } else {
                    Test-AkariSchemaNode -Value $m.Value -Schema $ap -Root $Root -Path $childPath -Errors $Errors
                }
            }
        }
    }

    # ---- combinators
    if ($has.ContainsKey('allOf')) {
        foreach ($s in @($has['allOf'])) {
            Test-AkariSchemaNode -Value $Value -Schema $s -Root $Root -Path $Path -Errors $Errors
        }
    }
    if ($has.ContainsKey('anyOf')) {
        $best = $null
        $passed = $false
        foreach ($s in @($has['anyOf'])) {
            $sub = Get-AkariSchemaNodeError -Value $Value -Schema $s -Root $Root -Path $Path
            if ($sub.Count -eq 0) { $passed = $true; break }
            if ($null -eq $best -or $sub.Count -lt $best.Count) { $best = $sub }
        }
        if (-not $passed) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'anyOf' -Message 'does not match any schema in anyOf; closest match errors follow'
            foreach ($e in $best) { $Errors.Add($e) }
        }
    }
    if ($has.ContainsKey('oneOf')) {
        $passCount = 0
        $best = $null
        foreach ($s in @($has['oneOf'])) {
            $sub = Get-AkariSchemaNodeError -Value $Value -Schema $s -Root $Root -Path $Path
            if ($sub.Count -eq 0) { $passCount++ }
            elseif ($null -eq $best -or $sub.Count -lt $best.Count) { $best = $sub }
        }
        if ($passCount -eq 0) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'oneOf' -Message 'does not match any schema in oneOf; closest match errors follow'
            foreach ($e in $best) { $Errors.Add($e) }
        } elseif ($passCount -gt 1) {
            Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'oneOf' -Message ("matches {0} schemas in oneOf, expected exactly 1" -f $passCount)
        }
    }
    if ($has.ContainsKey('not')) {
        $sub = Get-AkariSchemaNodeError -Value $Value -Schema $has['not'] -Root $Root -Path $Path
        if ($sub.Count -eq 0) { Add-AkariSchemaError -Errors $Errors -Path $Path -Keyword 'not' -Message 'must not match the schema in not' }
    }
    if ($has.ContainsKey('if')) {
        $cond = Get-AkariSchemaNodeError -Value $Value -Schema $has['if'] -Root $Root -Path $Path
        if ($cond.Count -eq 0) {
            if ($has.ContainsKey('then')) { Test-AkariSchemaNode -Value $Value -Schema $has['then'] -Root $Root -Path $Path -Errors $Errors }
        } else {
            if ($has.ContainsKey('else')) { Test-AkariSchemaNode -Value $Value -Schema $has['else'] -Root $Root -Path $Path -Errors $Errors }
        }
    }
}

function Test-AkariJsonSchema {
    <#
    .SYNOPSIS
        Validates a parsed JSON value against a parsed JSON Schema (draft-07 subset).
    .DESCRIPTION
        Returns every error found as objects with Path, Keyword and Message.
        An empty result means the value is valid.
    .PARAMETER Json
        The value to validate (output of ConvertFrom-Json or an equivalent in-memory value).
    .PARAMETER Schema
        The schema (output of ConvertFrom-Json, a hashtable or a boolean).
    .EXAMPLE
        $errors = @(Test-AkariJsonSchema -Json $data -Schema $schema)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [object]$Json,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Schema
    )
    $errors = New-Object System.Collections.Generic.List[object]
    Test-AkariSchemaNode -Value $Json -Schema $Schema -Root $Schema -Path '$' -Errors $errors
    foreach ($e in $errors) { Write-Output $e }
}

function Format-AkariSchemaError {
    <#
    .SYNOPSIS
        Formats validation errors as 'path: message' lines.
    .PARAMETER InputObject
        Errors returned by Test-AkariJsonSchema.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(ValueFromPipeline)]
        [AllowNull()]
        [object]$InputObject
    )
    process {
        if ($null -ne $InputObject) { '{0}: [{1}] {2}' -f $InputObject.Path, $InputObject.Keyword, $InputObject.Message }
    }
}

function Get-AkariSchemaRef {
    <#
    .SYNOPSIS
        Lists every $ref string used anywhere inside a schema (for 'all refs resolve' checks).
    .PARAMETER Schema
        Parsed schema.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Schema
    )
    $kind = Get-AkariJsonKind -Value $Schema
    if ($kind -eq 'object') {
        foreach ($m in (Get-AkariJsonMember -Object $Schema)) {
            if ($m.Name -eq '$ref' -and $m.Value -is [string]) { Write-Output $m.Value }
            else { Get-AkariSchemaRef -Schema $m.Value }
        }
    } elseif ($kind -eq 'array') {
        foreach ($i in $Schema) { Get-AkariSchemaRef -Schema $i }
    }
}
