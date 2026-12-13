#requires -Version 7.6
BeforeAll {
  Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
  Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Generators.psm1')) -DisableNameChecking -ErrorAction Stop
  Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Property.psm1')) -DisableNameChecking -ErrorAction Stop
  $null=Import-QuietTestLibrary -Name CiImages
}

Describe 'CI image fingerprint' {
  BeforeEach {
    $buildDirectory=[IO.Path]::Combine($TestDrive, 'build')
    $null=New-Item -ItemType Directory -Path $buildDirectory -Force
    $script:containerfile='FROM debian:bookworm-slim'
  }

  It 'shares a platform lock identity across architecture metadata and line endings' {
    [IO.File]::WriteAllText(([IO.Path]::Combine($buildDirectory, 'core-ci-packages.linux-x64.lock')), "# RuntimeIdentifier: linux-x64`npackage=1.2.3`n")
    [IO.File]::WriteAllText(([IO.Path]::Combine($buildDirectory, 'core-ci-packages.linux-arm64.lock')), "# RuntimeIdentifier: linux-arm64`r`npackage=1.2.3`r`n")

    $x64=Get-QuietCiFingerprint -WorkspaceRoot $TestDrive -InputPaths @('build/core-ci-packages.linux-x64.lock') -ContainerfileText $containerfile
    $arm64=Get-QuietCiFingerprint -WorkspaceRoot $TestDrive -InputPaths @('build/core-ci-packages.linux-arm64.lock') -ContainerfileText $containerfile

    $x64 | Should -BeExactly $arm64
  }

  It 'changes when a package version changes' {
    [IO.File]::WriteAllText(([IO.Path]::Combine($buildDirectory, 'core-ci-packages.linux-x64.lock')), "# RuntimeIdentifier: linux-x64`npackage=1.2.3`n")
    [IO.File]::WriteAllText(([IO.Path]::Combine($buildDirectory, 'core-ci-packages.linux-arm64.lock')), "# RuntimeIdentifier: linux-arm64`r`npackage=1.2.4`r`n")

    $x64=Get-QuietCiFingerprint -WorkspaceRoot $TestDrive -InputPaths @('build/core-ci-packages.linux-x64.lock') -ContainerfileText $containerfile
    $arm64=Get-QuietCiFingerprint -WorkspaceRoot $TestDrive -InputPaths @('build/core-ci-packages.linux-arm64.lock') -ContainerfileText $containerfile

    $x64 | Should -Not -BeExactly $arm64
  }

  It 'keeps ordinary input paths and parent fingerprints significant' {
    [IO.File]::WriteAllText(([IO.Path]::Combine($buildDirectory, 'ordinary.lock')), 'package=1.2.3')
    [IO.File]::WriteAllText(([IO.Path]::Combine($buildDirectory, 'other.lock')), 'package=1.2.3')
    $fingerprint=Get-QuietCiFingerprint -WorkspaceRoot $TestDrive -InputPaths @('build/ordinary.lock') -ContainerfileText $containerfile
    $otherPath=Get-QuietCiFingerprint -WorkspaceRoot $TestDrive -InputPaths @('build/other.lock') -ContainerfileText $containerfile
    $withParent=Get-QuietCiFingerprint -WorkspaceRoot $TestDrive -InputPaths @('build/ordinary.lock') -ContainerfileText $containerfile -ParentFingerprint ('a'*64)

    $fingerprint | Should -Not -BeExactly $otherPath
    $fingerprint | Should -Not -BeExactly $withParent
  }
}

Describe 'Unavailable GHCR cache during image preparation' {
  BeforeEach {
    $previousToken=$env:QUIETCLI_REGISTRY_TOKEN
    $env:QUIETCLI_REGISTRY_TOKEN=$null
    Mock -ModuleName CiImages Invoke-CiProcess {
      & $OnOutput ([pscustomobject]@{Stream='stdout';Text='{"OSType":"linux","Architecture":"aarch64"}'}) $State
      [pscustomobject]@{Outcome='Success'}
    }
    Mock -ModuleName CiImages Get-QuietCiRegistryDigest { 'sha256:'+('b'*64) }
    Mock -ModuleName CiImages Get-QuietCiBuildCacheOptions {}
    Mock -ModuleName CiImages Write-Warning {}
    Mock -ModuleName CiImages Invoke-WorkspaceNative {
      if($Arguments[0] -ceq 'pull') {throw 'Registry fixture: manifest unavailable'}
      if($Arguments[0] -cne 'build') {throw 'Unexpected native operation'}
    }
    Mock -ModuleName CiImages Get-QuietCiVerifiedImage { [pscustomobject]@{Id='local-image-id'} }
  }

  AfterEach {
    $env:QUIETCLI_REGISTRY_TOKEN=$previousToken
  }

  It 'builds and verifies a local image after a resolved digest fails to download' {
    $plan=[pscustomobject]@{
      Architecture='arm64'; Rid='linux-musl-arm64'; RegistryPath='fixture/alpine-arm64'
      Fingerprint=('a'*64); Source='https://example.invalid/source'; Arguments=@{}
      Base=$null; ContainerfileText='FROM scratch'
    }
    $receipt=Invoke-QuietCiImageBuild -Plan $plan -ContextDirectory $TestDrive -WorkspaceRoot $TestDrive -ArtifactPrefix local -RegistryCache -ContainerRuntime docker

    $receipt.Image | Should -BeExactly 'local-image-id'
    $receipt.CacheHit | Should -BeFalse
    $receipt.RegistryDigest | Should -BeNullOrEmpty
    $receipt.Published | Should -BeFalse
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 1 -Exactly -ParameterFilter { $Arguments[0] -ceq 'pull' }
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 1 -Exactly -ParameterFilter { $Arguments[0] -ceq 'build' }
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 0 -Exactly -ParameterFilter { $Arguments[0] -ceq 'push' }
    Should -Invoke -ModuleName CiImages Get-QuietCiVerifiedImage -Times 1 -Exactly -ParameterFilter {
      $Reference -ceq ('ghcr.io/fixture/alpine-arm64:'+('a'*64))
    }
  }

  It 'returns a cache miss without building when the caller owns parent preparation' {
    $plan=[pscustomobject]@{
      Architecture='arm64'; Rid='linux-musl-arm64'; RegistryPath='fixture/alpine-arm64'
      Fingerprint=('a'*64)
    }
    Invoke-QuietCiImageBuild -Plan $plan -ContextDirectory $TestDrive -WorkspaceRoot $TestDrive -ArtifactPrefix cache -RegistryCache -CacheOnly -ContainerRuntime docker |
      Should -BeNullOrEmpty

    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 1 -Exactly -ParameterFilter { $Arguments[0] -ceq 'pull' }
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 0 -Exactly -ParameterFilter { $Arguments[0] -cne 'pull' }
    Should -Invoke -ModuleName CiImages Get-QuietCiVerifiedImage -Times 0 -Exactly
  }

  It 'recovers from a registry HTTP timeout <Mode>' -ForEach @(
    @{Mode='during a regular build';CacheOnly=$false;Builds=1}
    @{Mode='while checking the final image before its parents';CacheOnly=$true;Builds=0}
  ) {
    Mock -ModuleName CiImages Get-QuietCiRegistryDigest {
      $timeout=[OperationCanceledException]::new('Registry fixture: HTTP client timeout',[TimeoutException]::new())
      [Threading.Tasks.Task]::FromException($timeout).GetAwaiter().GetResult()
    }
    $plan=[pscustomobject]@{
      Architecture='arm64'; Rid='linux-musl-arm64'; RegistryPath='fixture/alpine-arm64'
      Fingerprint=('a'*64); Source='https://example.invalid/source'; Arguments=@{}
      Base=$null; ContainerfileText='FROM scratch'
    }
    $receipt=Invoke-QuietCiImageBuild -Plan $plan -ContextDirectory $TestDrive -WorkspaceRoot $TestDrive -ArtifactPrefix timeout -RegistryCache -CacheOnly:$CacheOnly -ContainerRuntime docker -ErrorAction Stop

    if($CacheOnly) {$receipt|Should -BeNullOrEmpty}else {
      $receipt.Image|Should -BeExactly 'local-image-id'
      $receipt.CacheHit|Should -BeFalse
      $receipt.Published|Should -BeFalse
    }
    Should -Invoke -ModuleName CiImages Get-QuietCiRegistryDigest -Times 1 -Exactly
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times $Builds -Exactly -ParameterFilter { $Arguments[0] -ceq 'build' }
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 0 -Exactly -ParameterFilter { $Arguments[0] -cne 'build' }
    Should -Invoke -ModuleName CiImages Write-Warning -Times 1 -Exactly -ParameterFilter {
      $Message -ceq 'CI registry cache lookup timed out for linux-musl-arm64 (fixture/alpine-arm64).'
    }
  }

  It 'preserves a registry lookup error <Mode>' -ForEach @(
    @{Mode='for trusted publication';Publish=$true;ErrorText='Registry fixture: HTTP client timeout'}
    @{Mode='when registry metadata is invalid';Publish=$false;ErrorText='CiRegistryDigestInvalid'}
  ) {
    Mock -ModuleName CiImages Get-QuietCiRegistryDigest { throw 'CiRegistryDigestInvalid' }
    if($Publish) {
      Mock -ModuleName CiImages Get-QuietCiRegistryDigest {
        $timeout=[OperationCanceledException]::new('Registry fixture: HTTP client timeout',[TimeoutException]::new())
        [Threading.Tasks.Task]::FromException($timeout).GetAwaiter().GetResult()
      }
    }
    $variables=@{GITHUB_REPOSITORY='FrenchExDev2/QuietCli.PoSh';GITHUB_REF='refs/heads/develop';GITHUB_EVENT_NAME='push'}
    $previous=@{}
    try {
      foreach($name in $variables.Keys) {
        $previous[$name]=[Environment]::GetEnvironmentVariable($name)
        [Environment]::SetEnvironmentVariable($name,$variables[$name])
      }
      $plan=[pscustomobject]@{Architecture='arm64';Rid='linux-musl-arm64';RegistryPath='fixture/alpine-arm64';Fingerprint=('a'*64)}
      {Invoke-QuietCiImageBuild -Plan $plan -ContextDirectory $TestDrive -WorkspaceRoot $TestDrive -ArtifactPrefix failed -RegistryCache -PublishCache:$Publish -ContainerRuntime docker -ErrorAction Stop}|Should -Throw "*$ErrorText*"
    }finally {
      foreach($name in $previous.Keys) {[Environment]::SetEnvironmentVariable($name,$previous[$name])}
    }
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 0 -Exactly
    Should -Invoke -ModuleName CiImages Write-Warning -Times 0 -Exactly
  }
}

Describe 'GHCR image download' {
  BeforeEach {
    Mock -ModuleName CiImages Write-Warning {}
  }

  It 'pulls the immutable reference with <Runtime> and keeps a successful cache hit' -ForEach @(
    @{Runtime='docker';AuthArguments=@()}
    @{Runtime='podman';AuthArguments=@('--authfile','private.json')}
  ) {
    $reference='ghcr.io/fixture/image@sha256:'+('a'*64)
    $logPath=[IO.Path]::Combine($TestDrive,'pull.log')
    Mock -ModuleName CiImages Invoke-WorkspaceNative { [pscustomobject]@{Outcome='Success'} }

    InModuleScope CiImages -Parameters @{Runtime=$Runtime;AuthArguments=$AuthArguments;Reference=$reference;Root=$TestDrive;Log=$logPath} {
      Receive-QuietCiRegistryImage -Reference $Reference -ContainerRuntime $Runtime -AuthArguments $AuthArguments -WorkspaceRoot $Root -LogPath $Log |
        Should -BeTrue
    }

    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 1 -Exactly -ParameterFilter {
      $FilePath -ceq $Runtime -and
      ($Arguments -join '|') -ceq ((@('pull')+$AuthArguments+@($reference)) -join '|') -and
      $WorkingDirectory -ceq $TestDrive -and $TimeoutSeconds -eq 600 -and $LogPath -ceq $logPath
    }
    Should -Invoke -ModuleName CiImages Write-Warning -Times 0 -Exactly
  }

  It 'reports an unavailable read-only image and retains the diagnostic reference' {
    $reference='ghcr.io/fixture/image@sha256:'+('b'*64)
    $pullLog=[IO.Path]::Combine($TestDrive,'pull.log')
    Mock -ModuleName CiImages Invoke-WorkspaceNative { throw 'Registry fixture: manifest download timed out' }

    InModuleScope CiImages -Parameters @{Reference=$reference;Root=$TestDrive;Log=$pullLog} {
      $received=Receive-QuietCiRegistryImage -Reference $Reference -ContainerRuntime docker -AuthArguments @() -WorkspaceRoot $Root -LogPath $Log
      $received | Should -BeOfType ([bool])
      $received | Should -BeFalse
    }

    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 1 -Exactly
    Should -Invoke -ModuleName CiImages Write-Warning -Times 1 -Exactly -ParameterFilter {
      $Message -ceq "CI registry cache pull failed for $reference. See $pullLog."
    }
  }

  It 'propagates the original download error in publication mode' {
    Mock -ModuleName CiImages Invoke-WorkspaceNative { throw 'Registry fixture: manifest unavailable' }

    InModuleScope CiImages -Parameters @{Root=$TestDrive} {
      { Receive-QuietCiRegistryImage -Reference ('ghcr.io/fixture/image@sha256:'+('b'*64)) -ContainerRuntime docker -WorkspaceRoot $Root -LogPath ([IO.Path]::Combine($Root,'pull.log')) -PublishCache } |
        Should -Throw -ExpectedMessage 'Registry fixture: manifest unavailable'
    }

    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 1 -Exactly
    Should -Invoke -ModuleName CiImages Write-Warning -Times 0 -Exactly
  }
}

Describe 'CI image bundle handoff' {
  BeforeEach {
    $directory=[IO.Path]::Combine($TestDrive,[guid]::NewGuid().ToString('N'))
    $revision='a'*40
    $plan=@{Rid='linux-musl-arm64';Fingerprint=('b'*64)}
    $imageId='sha256:'+('c'*64)
    $consumerId='sha256:'+('d'*64)
    $transferRef='quietcli-ci-transfer:'+('b'*64)
    $receipts=@([pscustomobject]@{RuntimeIdentifier=$plan.Rid;Fingerprint=$plan.Fingerprint;Image=$imageId})
    Mock -ModuleName CiImages Invoke-WorkspaceNative {
      if($Arguments[1] -ceq 'save') {[IO.File]::WriteAllText($Arguments[3],'archive',[Text.Encoding]::UTF8)}
    }
    Mock -ModuleName CiImages Get-QuietCiVerifiedImage { [pscustomobject]@{Id=('sha256:'+('d'*64))} }
  }

  It 'saves and loads the exact verified image without a registry operation' {
    Export-QuietCiImageBundle -WorkspaceRoot $TestDrive -RuntimeIdentifier $plan.Rid -Directory $directory -Revision $revision -RunId 314 -Receipts $receipts
    Import-QuietCiImageBundle -Directory $directory -Plan $plan -Revision $revision -RunId 314 | Should -BeExactly $consumerId
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 3 -Exactly
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 1 -Exactly -ParameterFilter {
      $FilePath -ceq 'docker' -and ($Arguments -join '|') -ceq ('image|tag|'+$imageId+'|'+$transferRef)
    }
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 1 -Exactly -ParameterFilter {
      $FilePath -ceq 'docker' -and ($Arguments -join '|') -ceq ('image|save|--output|'+[IO.Path]::Combine($directory,'images.tar')+'|'+$transferRef)
    }
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 1 -Exactly -ParameterFilter {
      $FilePath -ceq 'docker' -and ($Arguments -join '|') -ceq ('image|load|--input|'+[IO.Path]::Combine($directory,'images.tar'))
    }
    Should -Invoke -ModuleName CiImages Get-QuietCiVerifiedImage -Times 1 -Exactly -ParameterFilter {
      $Reference -ceq $transferRef -and $Plan.Fingerprint -ceq ('b'*64) -and $ContainerRuntime -ceq 'docker'
    }
  }

  It 'rebinds a verified cached archive to a new revision and run without using Docker' {
    Export-QuietCiImageBundle -WorkspaceRoot $TestDrive -RuntimeIdentifier $plan.Rid -Directory $directory -Revision $revision -RunId 314 -Receipts $receipts
    $archive=[IO.Path]::Combine($directory,'images.tar')
    $hash=(Get-FileHash -LiteralPath $archive).Hash
    $nextRevision='e'*40
    Export-QuietCiImageBundle -RuntimeIdentifier $plan.Rid -Directory $directory -Revision $nextRevision -RunId 315 -CachedFingerprints $plan.Fingerprint
    $receipt=Get-Content -LiteralPath ([IO.Path]::Combine($directory,'bundle.json')) -Raw -Encoding utf8 | ConvertFrom-Json
    $receipt.Revision | Should -BeExactly $nextRevision
    $receipt.RunId | Should -BeExactly '315'
    $receipt.ArchiveSha256 | Should -BeExactly $hash
    (Get-FileHash -LiteralPath $archive).Hash | Should -BeExactly $hash
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 2 -Exactly
    Import-QuietCiImageBundle -Directory $directory -Plan $plan -Revision $nextRevision -RunId 315 | Should -BeExactly $consumerId
  }

  It 'rejects a cached archive with <Failure> and leaves the original receipt in place' -ForEach @(
    @{Failure='an unrelated image';Fingerprints=@('e'*64);Rid='linux-musl-arm64';Tamper=$false;ErrorText='CacheIdentityMismatch'}
    @{Failure='an additional image';Fingerprints=@(('b'*64),('e'*64));Rid='linux-musl-arm64';Tamper=$false;ErrorText='CacheIdentityMismatch'}
    @{Failure='a different RID';Fingerprints=@('b'*64);Rid='linux-arm64';Tamper=$false;ErrorText='CacheIdentityMismatch'}
    @{Failure='modified archive bytes';Fingerprints=@('b'*64);Rid='linux-musl-arm64';Tamper=$true;ErrorText='ArchiveMismatch'}
  ) {
    Export-QuietCiImageBundle -WorkspaceRoot $TestDrive -RuntimeIdentifier $plan.Rid -Directory $directory -Revision $revision -RunId 314 -Receipts $receipts
    $path=[IO.Path]::Combine($directory,'bundle.json')
    $original=Get-Content -LiteralPath $path -Raw -Encoding utf8
    if($Tamper) {[IO.File]::WriteAllText([IO.Path]::Combine($directory,'images.tar'),'modified',[Text.UTF8Encoding]::new($false))}
    {Export-QuietCiImageBundle -RuntimeIdentifier $Rid -Directory $directory -Revision ('e'*40) -RunId 315 -CachedFingerprints $Fingerprints} | Should -Throw "*CiImageBundle$ErrorText*"
    (Get-Content -LiteralPath $path -Raw -Encoding utf8) | Should -BeExactly $original
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 2 -Exactly
  }

  It 'rejects a <Field> mismatch before loading' -ForEach @(
    @{Field='SchemaVersion';Value=1;ErrorText='RunIdentityMismatch'}
    @{Field='Revision';Value=('f'*40);ErrorText='RunIdentityMismatch'}
    @{Field='RunId';Value='315';ErrorText='RunIdentityMismatch'}
    @{Field='RuntimeIdentifier';Value='linux-arm64';ErrorText='RunIdentityMismatch'}
    @{Field='Fingerprints';Value=@(('f'*64));ErrorText='ExpectedImageMissing'}
    @{Field='Fingerprints';Value=@(('B'*64));ErrorText='ExpectedImageMissing'}
    @{Field='ArchiveSha256';Value=('F'*64);ErrorText='ArchiveMismatch'}
  ) {
    Export-QuietCiImageBundle -WorkspaceRoot $TestDrive -RuntimeIdentifier $plan.Rid -Directory $directory -Revision $revision -RunId 314 -Receipts $receipts
    $path=[IO.Path]::Combine($directory,'bundle.json')
    $receipt=Get-Content -LiteralPath $path -Raw -Encoding utf8|ConvertFrom-Json -AsHashtable
    $receipt[$Field]=$Value
    [IO.File]::WriteAllText($path,($receipt|ConvertTo-Json -Depth 5),[Text.Encoding]::UTF8)
    {Import-QuietCiImageBundle -Directory $directory -Plan $plan -Revision $revision -RunId 314}|Should -Throw "*CiImageBundle$ErrorText*"
    Should -Invoke -ModuleName CiImages Invoke-WorkspaceNative -Times 0 -Exactly -ParameterFilter { $Arguments[1] -ceq 'load' }
  }
}

Describe 'CI image fingerprint build arguments' {
  BeforeEach {
    $buildDirectory=[IO.Path]::Combine($TestDrive,'build')
    $null=New-Item -ItemType Directory -Path $buildDirectory -Force
    [IO.File]::WriteAllText(
      [IO.Path]::Combine($buildDirectory,'input.lock'),
      'package=1.2.3'
    )
  }

  It 'changes when a build argument value changes' {
    $first=Get-QuietCiFingerprint `
      -WorkspaceRoot $TestDrive `
      -InputPaths @('build/input.lock') `
      -ContainerfileText 'FROM scratch' `
      -BuildArguments ([ordered]@{GIT_SHA256='a'*64})

    $second=Get-QuietCiFingerprint `
      -WorkspaceRoot $TestDrive `
      -InputPaths @('build/input.lock') `
      -ContainerfileText 'FROM scratch' `
      -BuildArguments ([ordered]@{GIT_SHA256='b'*64})

    $first | Should -Not -BeExactly $second
  }

  It 'is independent of build argument insertion order' {
    $first=Get-QuietCiFingerprint `
      -WorkspaceRoot $TestDrive `
      -InputPaths @('build/input.lock') `
      -ContainerfileText 'FROM scratch' `
      -BuildArguments ([ordered]@{A='one';B='two'})

    $second=Get-QuietCiFingerprint `
      -WorkspaceRoot $TestDrive `
      -InputPaths @('build/input.lock') `
      -ContainerfileText 'FROM scratch' `
      -BuildArguments ([ordered]@{B='two';A='one'})

    $first | Should -BeExactly $second
  }
}

Describe 'CI Containerfile stage references' {
  It 'accepts a reference to a previously declared stage' {
    $text=Get-QuietModuleContainerfile -Platform debian -Objective 'test' -Stages @(
      @{Name='builder';From='debian:bookworm-slim'}
      @{Name='runtime';From='builder'}
    )

    $text | Should -Match 'FROM builder AS runtime'
  }

  It 'rejects a FROM reference to a later stage' {
    {
      Get-QuietModuleContainerfile -Platform debian -Objective 'test' -Stages @(
        @{Name='builder';From='runtime'}
        @{Name='runtime';From='debian:bookworm-slim'}
      )
    } | Should -Throw '*CiContainerfileForwardStageReference*'
  }

  It 'rejects a COPY reference to a later stage' {
    {
      Get-QuietModuleContainerfile -Platform debian -Objective 'test' -Stages @(
        @{Name='builder';From='debian:bookworm-slim';Copy=@(@{Stage='runtime';Spec='/app /app'})}
        @{Name='runtime';From='debian:bookworm-slim'}
      )
    } | Should -Throw '*CiContainerfileForwardCopyReference*'
  }

  It 'rejects duplicate stage names' {
    {
      Get-QuietModuleContainerfile -Platform debian -Objective 'test' -Stages @(
        @{Name='builder';From='debian:bookworm-slim'}
        @{Name='builder';From='debian:bookworm-slim'}
      )
    } | Should -Throw '*CiContainerfileStageNameDuplicate*'
  }

  It 'renders ENTRYPOINT as valid JSON when an argument contains quotes' {
    $text=Get-QuietModuleContainerfile -Platform debian -Objective 'test' -Stages @(
      @{Name='runtime';From='debian:bookworm-slim';Entrypoint=@('pwsh','-Command','Write-Output "ok"')}
    )

    $line=@($text -split "`n" | Where-Object {$_ -like 'ENTRYPOINT *'})[0]
    { $line.Substring('ENTRYPOINT '.Length) | ConvertFrom-Json } | Should -Not -Throw
  }
}

Describe 'ConvertTo-QuietCiRegistryDiagnostic' {
  It 'redacts a token and its Base64 forms while keeping the surrounding text' {
    $null=Invoke-QuietProperty -Name 'registry-redaction' -Seed (Get-QuietTestSeed) -Count 128 -Generator {param($random)
      'synthetic-'+[Convert]::ToHexString([byte[]]@(1..24|ForEach-Object {$random.Next(0,256)}))
    } -Property {param($token)
      $encoded=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($token))
      $basic=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('fixture:'+$token))
      $redacted=ConvertTo-QuietCiRegistryDiagnostic -Text "denied é漢 $token $encoded $basic" -Token $token -Actor 'fixture'
      $redacted -ceq 'denied é漢 [REDACTED] [REDACTED] [REDACTED]'
    }
  }

  It 'bounds malformed text to one printable line of at most 2048 characters' -ForEach @(
    @{Text="`0`n`r$([char]0x1B)[31mdenied"}
    @{Text=('x'*10000)}
    @{Text='ghs_syntheticToken123456789'}
    @{Text=("é`u{7F}"*3000)}
  ) {
    $observed=ConvertTo-QuietCiRegistryDiagnostic -Text $Text
    $observed.Length|Should -BeLessOrEqual 2048
    $observed|Should -Not -Match '[\x00-\x1F\x7F]'
    $observed|Should -Not -Match 'ghs_synthetic'
  }

  It 'redacts a raw GitHub token' {
    ConvertTo-QuietCiRegistryDiagnostic -Text 'token=ghp_abcdef1234567890' -Token 'ghp_abcdef1234567890' -Actor 'user' | Should -BeExactly 'token=[REDACTED]'
  }

  It 'redacts a GitHub PAT' {
    ConvertTo-QuietCiRegistryDiagnostic -Text 'auth=github_pat_abc123def456' | Should -BeExactly 'auth=[REDACTED]'
  }

  It 'redacts actor+token basic auth base64' {
    $base64=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('user:mytoken'))
    ConvertTo-QuietCiRegistryDiagnostic -Text "creds=$base64" -Token 'mytoken' -Actor 'user' | Should -BeExactly 'creds=[REDACTED]'
  }

  It 'removes ANSI escape sequences' {
    ConvertTo-QuietCiRegistryDiagnostic -Text ("hello" + [char]0x1B + "[31mworld") | Should -BeExactly 'helloworld'
  }

  It 'replaces control characters with spaces' {
    ConvertTo-QuietCiRegistryDiagnostic -Text "a`tb" | Should -BeExactly 'a b'
  }

  It 'truncates text longer than 2048 characters' {
    $long='a'*3000
    ConvertTo-QuietCiRegistryDiagnostic -Text $long | Should -BeExactly ('a'*2048)
  }

  It 'returns empty text unchanged' {
    ConvertTo-QuietCiRegistryDiagnostic -Text '' | Should -BeExactly ''
  }
}

Describe 'Get-QuietCiBuildCommand' {
  It 'returns docker buildx command when cached' {
    Get-QuietCiBuildCommand -ContainerRuntime docker -Cached -DockerContext mybuilder | Should -BeExactly @('buildx','build','--builder','mybuilder','--load')
  }

  It 'throws on invalid docker context when cached' {
    { Get-QuietCiBuildCommand -ContainerRuntime docker -Cached -DockerContext 'bad context!' } | Should -Throw 'CiDockerContextInvalid'
  }

  It 'returns simple build command for docker without cached' {
    Get-QuietCiBuildCommand -ContainerRuntime docker | Should -BeExactly @('build')
  }

  It 'returns simple build command for podman' {
    Get-QuietCiBuildCommand -ContainerRuntime podman | Should -BeExactly @('build')
  }
}

Describe 'Get-QuietCiImagePlan' {
  It 'throws when Core contract is missing' {
    { Get-QuietCiImagePlan -WorkspaceRoot $TestDrive -RuntimeIdentifier linux-x64 } | Should -Throw '*CiCoreContractMissing*'
  }
}

Describe 'Get-QuietCiLocalImageArchitecture' {
  It 'reads architecture from container runtime inspection' {
    $observed=@{Json=[Text.StringBuilder]::new()}
    Mock -ModuleName CiImages Invoke-CiProcess {
      & $OnOutput ([pscustomobject]@{Stream='stdout';Text='{"Architecture":"amd64"}'}) $State
      [pscustomobject]@{Outcome='Success'}
    }
    Get-QuietCiLocalImageArchitecture -Reference 'myimage@sha256:abc' -ContainerRuntime docker | Should -BeExactly 'amd64'
  }

  It 'throws when image inspection fails' {
    Mock -ModuleName CiImages Invoke-CiProcess {
      [pscustomobject]@{Outcome='Failed'}
    }
    { Get-QuietCiLocalImageArchitecture -Reference 'myimage' -ContainerRuntime docker } | Should -Throw 'CiImageInspectionFailed'
  }
}

Describe 'Get-QuietCiModuleImagePlan' {
  It 'throws when Core contract is missing' {
    $fragment=@{Platform='debian';Objective='test';Stages=@(@{Name='runtime';From='debian:bookworm-slim'})}
    { Get-QuietCiModuleImagePlan -WorkspaceRoot $TestDrive -RuntimeIdentifier linux-x64 -Module test -ContainerfileFragment $fragment -ModuleArguments @{} -ModuleInputPaths @('scripts/Fetch-Test.ps1') } | Should -Throw '*CiCoreContractMissing*'
  }
}

Describe 'Read-QuietCiRegistryDocument' {
  It 'throws when document digest does not match' {
    $bytes=[Text.Encoding]::UTF8.GetBytes('{}')
    $content=[System.Net.Http.StringContent]::new([Text.Encoding]::UTF8.GetString($bytes))
    $response=[System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::OK)
    $response.Content=$content
    { Read-QuietCiRegistryDocument -Response $response -Digest 'sha256:deadbeef' } | Should -Throw 'CiRegistryDocumentIdentityInvalid'
  }

  It 'returns parsed document when digest matches' {
    $bytes=[Text.Encoding]::UTF8.GetBytes('{"schemaVersion":2}')
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    $content=[System.Net.Http.StringContent]::new([Text.Encoding]::UTF8.GetString($bytes))
    $response=[System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::OK)
    $response.Content=$content
    $result=Read-QuietCiRegistryDocument -Response $response -Digest "sha256:$hash"
    $result['schemaVersion'] | Should -BeExactly 2
  }

  It 'throws when document is not a dictionary' {
    $bytes=[Text.Encoding]::UTF8.GetBytes('"just a string"')
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    $content=[System.Net.Http.StringContent]::new([Text.Encoding]::UTF8.GetString($bytes))
    $response=[System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::OK)
    $response.Content=$content
    { Read-QuietCiRegistryDocument -Response $response -Digest "sha256:$hash" } | Should -Throw 'CiRegistryDocumentInvalid'
  }

  It 'throws when manifest schemaVersion is not 2 in non-configuration mode' {
    $bytes=[Text.Encoding]::UTF8.GetBytes('{"schemaVersion":1}')
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    $content=[System.Net.Http.StringContent]::new([Text.Encoding]::UTF8.GetString($bytes))
    $response=[System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::OK)
    $response.Content=$content
    { Read-QuietCiRegistryDocument -Response $response -Digest "sha256:$hash" } | Should -Throw 'CiRegistryDocumentInvalid'
  }
}
