#Requires -Version 5.1
# Pester 5 - tests of the draft-07 subset validator used by the manifest tests.

BeforeAll {
    . (Join-Path $PSScriptRoot 'JsonSchemaLite.ps1')

    function Get-TestSchemaError {
        param(
            [Parameter(Mandatory)][string]$JsonText,
            [Parameter(Mandatory)][string]$SchemaText
        )
        $data = ConvertFrom-Json -InputObject $JsonText
        $schema = ConvertFrom-Json -InputObject $SchemaText
        $errors = @(Test-AkariJsonSchema -Json $data -Schema $schema)
        return , $errors
    }
}

Describe 'Get-AkariJsonKind' {
    It 'classifies <Text> as <Kind>' -ForEach @(
        @{ Text = '{"v":null}'; Kind = 'null' }
        @{ Text = '{"v":true}'; Kind = 'boolean' }
        @{ Text = '{"v":3}'; Kind = 'integer' }
        @{ Text = '{"v":4294967295}'; Kind = 'integer' }
        @{ Text = '{"v":2.0}'; Kind = 'integer' }
        @{ Text = '{"v":2.5}'; Kind = 'number' }
        @{ Text = '{"v":"x"}'; Kind = 'string' }
        @{ Text = '{"v":[]}'; Kind = 'array' }
        @{ Text = '{"v":{}}'; Kind = 'object' }
    ) {
        $v = (ConvertFrom-Json -InputObject $Text).v
        Get-AkariJsonKind -Value $v | Should -Be $Kind
    }

    It 'treats hashtables as objects and lists as arrays' {
        Get-AkariJsonKind -Value @{ a = 1 } | Should -Be 'object'
        Get-AkariJsonKind -Value (New-Object System.Collections.Generic.List[object]) | Should -Be 'array'
    }
}

Describe 'type' {
    It 'accepts a matching type' {
        Get-TestSchemaError -JsonText '"a"' -SchemaText '{"type":"string"}' | Should -BeNullOrEmpty
    }
    It 'rejects a wrong type with the root path' {
        $e = Get-TestSchemaError -JsonText '1' -SchemaText '{"type":"string"}'
        $e.Count | Should -Be 1
        $e[0].Path | Should -Be '$'
        $e[0].Keyword | Should -Be 'type'
    }
    It 'accepts an integer where number is expected' {
        Get-TestSchemaError -JsonText '7' -SchemaText '{"type":"number"}' | Should -BeNullOrEmpty
    }
    It 'rejects a fraction where integer is expected' {
        (Get-TestSchemaError -JsonText '7.5' -SchemaText '{"type":"integer"}').Count | Should -Be 1
    }
    It 'supports a list of types' {
        Get-TestSchemaError -JsonText 'null' -SchemaText '{"type":["string","null"]}' | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText 'true' -SchemaText '{"type":["string","null"]}').Count | Should -Be 1
    }
}

Describe 'objects' {
    BeforeAll {
        $script:ObjSchema = '{"type":"object","required":["id"],"additionalProperties":false,"properties":{"id":{"type":"string"},"n":{"type":"integer"}}}'
    }
    It 'reports a missing required property' {
        $e = Get-TestSchemaError -JsonText '{"n":1}' -SchemaText $script:ObjSchema
        $e.Count | Should -Be 1
        $e[0].Keyword | Should -Be 'required'
        $e[0].Message | Should -Match "'id'"
    }
    It 'reports additional properties with their path' {
        $e = Get-TestSchemaError -JsonText '{"id":"a","extra":1}' -SchemaText $script:ObjSchema
        $e.Count | Should -Be 1
        $e[0].Path | Should -Be '$.extra'
        $e[0].Keyword | Should -Be 'additionalProperties'
    }
    It 'validates nested property values' {
        $e = Get-TestSchemaError -JsonText '{"id":"a","n":"x"}' -SchemaText $script:ObjSchema
        $e[0].Path | Should -Be '$.n'
    }
    It 'validates additionalProperties given as a schema' {
        $s = '{"type":"object","additionalProperties":{"type":"string"}}'
        Get-TestSchemaError -JsonText '{"a":"x","b":"y"}' -SchemaText $s | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '{"a":"x","b":2}' -SchemaText $s)[0].Path | Should -Be '$.b'
    }
    It 'applies patternProperties' {
        $s = '{"type":"object","patternProperties":{"^x-":{"type":"integer"}},"additionalProperties":false}'
        Get-TestSchemaError -JsonText '{"x-a":1}' -SchemaText $s | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '{"y":1}' -SchemaText $s).Count | Should -Be 1
    }
    It 'checks propertyNames' {
        $s = '{"type":"object","propertyNames":{"pattern":"^[a-z.]+$"}}'
        Get-TestSchemaError -JsonText '{"nav.inicio":"x"}' -SchemaText $s | Should -BeNullOrEmpty
        $e = Get-TestSchemaError -JsonText '{"Nav":"x"}' -SchemaText $s
        $e[0].Keyword | Should -Be 'propertyNames'
    }
    It 'checks minProperties and maxProperties' {
        (Get-TestSchemaError -JsonText '{}' -SchemaText '{"minProperties":1}').Count | Should -Be 1
        (Get-TestSchemaError -JsonText '{"a":1,"b":2}' -SchemaText '{"maxProperties":1}').Count | Should -Be 1
    }
    It 'quotes property names that are not identifiers' {
        $e = Get-TestSchemaError -JsonText '{"a b":1}' -SchemaText '{"additionalProperties":false}'
        $e[0].Path | Should -Be "`$['a b']"
    }
    It 'accepts hashtables as data' {
        $schema = ConvertFrom-Json -InputObject $script:ObjSchema
        @(Test-AkariJsonSchema -Json @{ id = 'a'; n = 2 } -Schema $schema) | Should -BeNullOrEmpty
    }
}

Describe 'arrays' {
    It 'validates every item and reports the index' {
        $e = Get-TestSchemaError -JsonText '[1,"x",3]' -SchemaText '{"type":"array","items":{"type":"integer"}}'
        $e.Count | Should -Be 1
        $e[0].Path | Should -Be '$[1]'
    }
    It 'checks minItems and maxItems' {
        (Get-TestSchemaError -JsonText '[]' -SchemaText '{"minItems":1}').Count | Should -Be 1
        (Get-TestSchemaError -JsonText '[1,2]' -SchemaText '{"maxItems":1}').Count | Should -Be 1
        Get-TestSchemaError -JsonText '[1]' -SchemaText '{"minItems":1,"maxItems":1}' | Should -BeNullOrEmpty
    }
    It 'detects duplicates with uniqueItems' {
        $e = Get-TestSchemaError -JsonText '["a","b","a"]' -SchemaText '{"uniqueItems":true}'
        $e.Count | Should -Be 1
        $e[0].Path | Should -Be '$[2]'
    }
    It 'treats objects with the same members in any order as duplicates' {
        (Get-TestSchemaError -JsonText '[{"a":1,"b":2},{"b":2,"a":1}]' -SchemaText '{"uniqueItems":true}').Count | Should -Be 1
    }
    It 'supports contains' {
        Get-TestSchemaError -JsonText '[1,"x"]' -SchemaText '{"contains":{"type":"string"}}' | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '[1,2]' -SchemaText '{"contains":{"type":"string"}}').Count | Should -Be 1
    }
    It 'supports tuple items' {
        $s = '{"items":[{"type":"string"},{"type":"integer"}]}'
        Get-TestSchemaError -JsonText '["a",1]' -SchemaText $s | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '[1,1]' -SchemaText $s)[0].Path | Should -Be '$[0]'
    }
}

Describe 'scalars' {
    It 'checks enum' {
        Get-TestSchemaError -JsonText '"medio"' -SchemaText '{"enum":["baixo","medio","alto"]}' | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '"Medio"' -SchemaText '{"enum":["baixo","medio","alto"]}')[0].Keyword | Should -Be 'enum'
    }
    It 'accepts null inside enum' {
        Get-TestSchemaError -JsonText 'null' -SchemaText '{"enum":["a",null]}' | Should -BeNullOrEmpty
    }
    It 'checks const, including 1 equal to 1.0' {
        Get-TestSchemaError -JsonText '1.0' -SchemaText '{"const":1}' | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '2' -SchemaText '{"const":1}').Count | Should -Be 1
        (Get-TestSchemaError -JsonText '"1"' -SchemaText '{"const":1}').Count | Should -Be 1
    }
    It 'checks pattern without implicit anchors' {
        Get-TestSchemaError -JsonText '"abc.reg"' -SchemaText '{"pattern":"\\.reg$"}' | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '"abc.ps1"' -SchemaText '{"pattern":"\\.reg$"}')[0].Keyword | Should -Be 'pattern'
    }
    It 'checks minLength and maxLength' {
        (Get-TestSchemaError -JsonText '""' -SchemaText '{"minLength":1}').Count | Should -Be 1
        (Get-TestSchemaError -JsonText '"abcd"' -SchemaText '{"maxLength":3}').Count | Should -Be 1
    }
    It 'checks minimum and maximum, including the DWord range' {
        $s = '{"type":"integer","minimum":0,"maximum":4294967295}'
        Get-TestSchemaError -JsonText '4294967295' -SchemaText $s | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '4294967296' -SchemaText $s)[0].Keyword | Should -Be 'maximum'
        (Get-TestSchemaError -JsonText '-1' -SchemaText $s)[0].Keyword | Should -Be 'minimum'
    }
    It 'checks exclusiveMinimum and exclusiveMaximum' {
        (Get-TestSchemaError -JsonText '0' -SchemaText '{"exclusiveMinimum":0}').Count | Should -Be 1
        (Get-TestSchemaError -JsonText '10' -SchemaText '{"exclusiveMaximum":10}').Count | Should -Be 1
    }
    It 'ignores string keywords on numbers and number keywords on strings' {
        Get-TestSchemaError -JsonText '5' -SchemaText '{"minLength":10,"pattern":"^x$"}' | Should -BeNullOrEmpty
        Get-TestSchemaError -JsonText '"x"' -SchemaText '{"minimum":10}' | Should -BeNullOrEmpty
    }
}

Describe 'combinators' {
    It 'allOf requires every schema' {
        (Get-TestSchemaError -JsonText '"ab"' -SchemaText '{"allOf":[{"minLength":1},{"maxLength":1}]}').Count | Should -Be 1
    }
    It 'anyOf passes when one schema matches' {
        Get-TestSchemaError -JsonText '"x"' -SchemaText '{"anyOf":[{"type":"integer"},{"type":"string"}]}' | Should -BeNullOrEmpty
    }
    It 'anyOf fails with details of the closest schema' {
        $e = Get-TestSchemaError -JsonText 'true' -SchemaText '{"anyOf":[{"type":"integer"},{"type":"string"}]}'
        $e[0].Keyword | Should -Be 'anyOf'
        $e.Count | Should -BeGreaterThan 1
    }
    It 'oneOf passes with exactly one match' {
        Get-TestSchemaError -JsonText '5' -SchemaText '{"oneOf":[{"type":"string"},{"type":"integer"}]}' | Should -BeNullOrEmpty
    }
    It 'oneOf fails when several schemas match' {
        $e = Get-TestSchemaError -JsonText '5' -SchemaText '{"oneOf":[{"type":"number"},{"type":"integer"}]}'
        $e.Count | Should -Be 1
        $e[0].Message | Should -Match 'matches 2'
    }
    It 'oneOf fails when no schema matches' {
        (Get-TestSchemaError -JsonText 'true' -SchemaText '{"oneOf":[{"type":"number"},{"type":"string"}]}')[0].Keyword | Should -Be 'oneOf'
    }
    It 'not inverts the schema' {
        Get-TestSchemaError -JsonText '1' -SchemaText '{"not":{"type":"string"}}' | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '"a"' -SchemaText '{"not":{"type":"string"}}')[0].Keyword | Should -Be 'not'
    }
    It 'if/then/else picks the right branch' {
        $s = '{"if":{"required":["tipo"],"properties":{"tipo":{"const":"registry"}}},"then":{"required":["registry"]},"else":{"required":["aplicar"]}}'
        Get-TestSchemaError -JsonText '{"tipo":"registry","registry":[]}' -SchemaText $s | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '{"tipo":"registry"}' -SchemaText $s)[0].Message | Should -Match 'registry'
        (Get-TestSchemaError -JsonText '{"tipo":"ps1"}' -SchemaText $s)[0].Message | Should -Match 'aplicar'
    }
}

Describe 'boolean schemas and $ref' {
    It 'false schema rejects a present property' {
        $e = Get-TestSchemaError -JsonText '{"a":1}' -SchemaText '{"properties":{"a":false}}'
        $e[0].Path | Should -Be '$.a'
    }
    It 'true schema accepts anything' {
        Get-TestSchemaError -JsonText '{"a":[1,{"b":null}]}' -SchemaText '{"properties":{"a":true}}' | Should -BeNullOrEmpty
    }
    It 'resolves #/definitions references' {
        $s = '{"definitions":{"risco":{"enum":["baixo","alto"]}},"properties":{"r":{"$ref":"#/definitions/risco"}}}'
        Get-TestSchemaError -JsonText '{"r":"baixo"}' -SchemaText $s | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '{"r":"x"}' -SchemaText $s)[0].Path | Should -Be '$.r'
    }
    It 'resolves the root reference for recursive schemas' {
        $s = '{"type":"object","properties":{"child":{"$ref":"#"},"v":{"type":"integer"}}}'
        Get-TestSchemaError -JsonText '{"child":{"child":{"v":1}}}' -SchemaText $s | Should -BeNullOrEmpty
        (Get-TestSchemaError -JsonText '{"child":{"child":{"v":"x"}}}' -SchemaText $s)[0].Path | Should -Be '$.child.child.v'
    }
    It 'reports a reference that cannot be resolved' {
        (Get-TestSchemaError -JsonText '1' -SchemaText '{"$ref":"#/definitions/nada"}')[0].Keyword | Should -Be '$ref'
    }
    It 'lists every reference of a schema' {
        $s = ConvertFrom-Json -InputObject '{"a":{"$ref":"#/definitions/x"},"b":[{"$ref":"#"}]}'
        @(Get-AkariSchemaRef -Schema $s) | Should -Be @('#/definitions/x', '#')
    }
}

Describe 'Format-AkariSchemaError' {
    It 'formats path, keyword and message' {
        $e = Get-TestSchemaError -JsonText '{"a":1}' -SchemaText '{"additionalProperties":false}'
        ($e | Format-AkariSchemaError) | Should -Be "`$.a: [additionalProperties] property 'a' is not allowed"
    }
}
