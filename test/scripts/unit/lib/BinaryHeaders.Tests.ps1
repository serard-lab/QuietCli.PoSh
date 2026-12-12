#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -Force -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name BinaryHeaders

    function New-TestPeImage {
        param(
            [Parameter(Mandatory)][string]$Path,
            [uint16]$Machine=0x8664,
            [uint32]$PeOffset=0x40,
            [string]$Signature='PE'
        )
        $bytes=[byte[]]::new(0x80)
        $bytes[0]=0x4d
        $bytes[1]=0x5a
        [Array]::Copy([BitConverter]::GetBytes($PeOffset),0,$bytes,0x3c,4)
        if($PeOffset -le ($bytes.Length-6)){
            $signatureBytes=if($Signature -ceq 'PE'){[byte[]]@(0x50,0x45,0x00,0x00)}else{[byte[]]@(0x58,0x58,0x00,0x00)}
            [Array]::Copy($signatureBytes,0,$bytes,[int]$PeOffset,4)
            [Array]::Copy([BitConverter]::GetBytes($Machine),0,$bytes,[int]$PeOffset+4,2)
        }
        [IO.File]::WriteAllBytes($Path,$bytes)
        return $Path
    }
}

Describe 'Get-QuietPeMachine' {
    It 'reads the machine field for <Architecture> PE images' -ForEach @(
        @{Architecture='x86';Machine=[uint16]0x014c}
        @{Architecture='x64';Machine=[uint16]0x8664}
        @{Architecture='ARM64';Machine=[uint16]0xaa64}
    ) {
        $path=[IO.Path]::Combine($TestDrive,($Architecture+'.exe'))
        New-TestPeImage -Path $path -Machine $Machine | Out-Null

        Get-QuietPeMachine -Path $path | Should -Be $Machine
    }

    It 'rejects a file shorter than the DOS header' {
        $path=[IO.Path]::Combine($TestDrive,'truncated.exe')
        [IO.File]::WriteAllBytes($path,[byte[]]::new(32))

        { Get-QuietPeMachine -Path $path } | Should -Throw -ExpectedMessage 'InvalidPeHeader'
    }

    It 'rejects a file without the DOS MZ signature' {
        $path=[IO.Path]::Combine($TestDrive,'not-mz.exe')
        $bytes=[byte[]]::new(0x80)
        [IO.File]::WriteAllBytes($path,$bytes)

        { Get-QuietPeMachine -Path $path } | Should -Throw -ExpectedMessage 'InvalidPeHeader'
    }

    It 'rejects a PE offset that points outside the file' {
        $path=[IO.Path]::Combine($TestDrive,'bad-offset.exe')
        New-TestPeImage -Path $path -PeOffset 0x7d | Out-Null

        { Get-QuietPeMachine -Path $path } | Should -Throw -ExpectedMessage 'InvalidPeOffset'
    }

    It 'rejects an invalid PE signature' {
        $path=[IO.Path]::Combine($TestDrive,'bad-signature.exe')
        New-TestPeImage -Path $path -Signature 'XX' | Out-Null

        { Get-QuietPeMachine -Path $path } | Should -Throw -ExpectedMessage 'InvalidPeSignature'
    }

    It 'rejects a missing file without masking the filesystem error' {
        $path=[IO.Path]::Combine($TestDrive,'missing.exe')

        { Get-QuietPeMachine -Path $path } | Should -Throw
    }
}
