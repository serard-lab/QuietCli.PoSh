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

Describe 'CI images in process' {
  BeforeAll {
    $script:images=(Get-Command Invoke-QuietCiImageBuild -CommandType Function).Module
    $script:inputRoot=[IO.Path]::Combine($TestDrive,'image-inputs')
    $null=New-QuietTestFile ([IO.Path]::Combine($script:inputRoot,'build','input.lock')) 'input'
    $script:digestOf={param([string]$Text) 'sha256:'+[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).ToLowerInvariant()}
    $script:imagePlan={[pscustomobject]@{
        Architecture='x64';Rid='linux-x64';RegistryPath='fixture/image';Fingerprint=('f'*64);Source='https://example.invalid/source'
        Arguments=[ordered]@{A='1'};Base=('docker.io/library/debian@sha256:'+('c'*64));Dockerfile='build/Containerfile';ContainerfileText='FROM scratch'}}
  }

  Context 'inputs' {
    It 'refuses a build argument <Name>' -ForEach @(
      @{Name='name that is not an identifier';Arguments=@{'bad-name'='x'};Expected='CiImageBuildArgumentNameInvalid: bad-name'}
      @{Name='without a value';Arguments=@{EMPTY=$null};Expected='CiImageBuildArgumentValueNull: EMPTY'}
    ) {
      {Get-QuietCiFingerprint -WorkspaceRoot $script:inputRoot -InputPaths @('build/input.lock') -ContainerfileText 'FROM scratch' -BuildArguments $Arguments}|Should -Throw $Expected
    }

    It 'refuses Containerfile stages that are <Name>' -ForEach @(
      @{Name='missing';Stages=@();Expected='CiContainerfileStagesRequired'}
      @{Name='badly named';Stages=@(@{Name='-bad'});Expected='CiContainerfileStageNameInvalid'}
      @{Name='copying without a spec';Stages=@(@{Name='one';From='debian'},[pscustomobject]@{Name='two';From='debian';Copy=@([pscustomobject]@{Stage='one'})});Expected='CiContainerfileCopyDeclarationInvalid'}
      @{Name='copying an object without a stage';Stages=@(@{Name='one';From='debian';Copy=@([pscustomobject]@{Spec='/a /b'})});Expected='CiContainerfileCopyDeclarationInvalid'}
      @{Name='based on Core without its reference';Stages=@(@{Name='final'});Expected='CiImageDefaultParentReferenceRequired'}
    ) {
      {Get-QuietModuleContainerfile -Platform debian -Objective 'fixture' -Stages $Stages}|Should -Throw $Expected
    }

    It 'renders a copy declared as an object' {
      $text=Get-QuietModuleContainerfile -Platform alpine -Objective 'fixture' -Stages @(@{Name='one';From='alpine'},[pscustomobject]@{Name='two';From='alpine';Copy=@([pscustomobject]@{Stage='one';Spec='/a /b'})})
      $text|Should -Match 'COPY --from=one /a /b'
    }

    It 'refuses a module plan whose <Name>' -ForEach @(
      @{Name='parent is another platform';Rid='linux-x64';Parent=@{Rid='linux-arm64';Architecture='arm64';Platform='debian';Fingerprint=('a'*64)};Fragment='debian';Expected='CiModuleParentPlanIdentityMismatch'}
      @{Name='fragment is another distribution';Rid='linux-x64';Parent=@{Rid='linux-x64';Architecture='x64';Platform='debian';Fingerprint=('a'*64)};Fragment='alpine';Expected='CiModuleContainerfilePlatformMismatch'}
    ) {
      $fragment=[pscustomobject]@{Platform=$Fragment;Objective='fixture';Stages=@(@{Name='final'})}
      {Get-QuietCiModuleImagePlan -WorkspaceRoot $TestDrive -RuntimeIdentifier $Rid -Module Git -ContainerfileFragment $fragment -ModuleArguments @{A='1'} -ModuleInputPaths @('unused') -ParentPlan ([pscustomobject]$Parent)}|Should -Throw $Expected
    }
  }

  Context 'local image identity' {
    BeforeEach {
      $script:inspection=@{Outcome='Success'}
      $script:inspected=@{Id=('sha256:'+('d'*64));Architecture='amd64';Os='linux';Labels=@{'org.frenchexdev.quietcli2.inputs'=('f'*64);'org.opencontainers.image.source'='https://example.invalid/source'}}
      $script:inspectDoubles=@{'Invoke-CiProcess'={param($FilePath,$ArgumentList,$TimeoutSeconds,$State,$OnOutput)
          $text=if($script:inspected -is [string]){$script:inspected}else{ConvertTo-Json -InputObject @($script:inspected) -Depth 5 -Compress}
          & $OnOutput ([pscustomobject]@{Stream='stderr';Text='ignored'}) $State
          & $OnOutput ([pscustomobject]@{Stream='stdout';Text=$text}) $State
          [pscustomobject]$script:inspection}}
    }

    It 'returns the inspected image when its identity, platform and labels match (<Name>)' -ForEach @(
      @{Name='Docker labels';Podman=$false}
      @{Name='Podman configuration labels';Podman=$true}
      @{Name='an arm64 image';Podman=$false;Arm=$true}
    ) {
      if($Podman){$script:inspected=@{Id=('d'*64);Architecture='amd64';Os='linux';Config=@{Labels=$script:inspected.Labels}}}
      $plan=& $script:imagePlan
      if($Arm){$script:inspected.Architecture='arm64';$plan.Architecture='arm64'}
      Use-QuietTestFunctionDouble -Module $script:images -Doubles $script:inspectDoubles -Action {
        (Get-QuietCiVerifiedImage -Plan $plan -Reference 'image' -ContainerRuntime docker).Os|Should -BeExactly 'linux'
      }
    }

    It 'refuses <Name>' -ForEach @(
      @{Name='a failed inspection';Case='failed';Expected='CiImageInspectionFailed'}
      @{Name='oversized metadata';Case='large';Expected='CiImageMetadataTooLarge'}
      @{Name='two images';Case='two';Expected='CiImageIdentityMismatch'}
      @{Name='another architecture';Case='arch';Expected='CiImageIdentityMismatch'}
      @{Name='another operating system';Case='os';Expected='CiImageIdentityMismatch'}
      @{Name='a mutable identifier';Case='id';Expected='CiImageIdentityMismatch'}
      @{Name='another input fingerprint';Case='fingerprint';Expected='CiImageIdentityMismatch'}
      @{Name='another source';Case='source';Expected='CiImageIdentityMismatch'}
    ) {
      switch($Case){
        'failed'{$script:inspection=@{Outcome='Failed'}}
        'large'{$script:inspected='x'*65537}
        'two'{$script:inspected='[{"Id":"a"},{"Id":"b"}]'}
        'arch'{$script:inspected.Architecture='arm64'}
        'os'{$script:inspected.Os='windows'}
        'id'{$script:inspected.Id='mutable:tag'}
        'fingerprint'{$script:inspected.Labels['org.frenchexdev.quietcli2.inputs']='e'*64}
        'source'{$script:inspected.Labels['org.opencontainers.image.source']='https://example.invalid/other'}
      }
      Use-QuietTestFunctionDouble -Module $script:images -Doubles $script:inspectDoubles -Action {
        {Get-QuietCiVerifiedImage -Plan (& $script:imagePlan) -Reference 'image' -ContainerRuntime docker}|Should -Throw $Expected
      }
    }
  }

  Context 'registry protocol' {
    BeforeAll {
      if(-not ('QuietTestRegistryHandler' -as [type])){
        Add-Type -TypeDefinition @'
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
public sealed class QuietTestRegistryHandler : HttpMessageHandler {
    public readonly Dictionary<string, HttpResponseMessage> Responses = new Dictionary<string, HttpResponseMessage>();
    public readonly List<string> Authorizations = new List<string>();
    public readonly List<string> Requests = new List<string>();
    public readonly List<string> Accepts = new List<string>();
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) {
        Authorizations.Add(request.Headers.Authorization == null ? "" : request.Headers.Authorization.Scheme);
        Requests.Add(request.RequestUri.OriginalString);
        Accepts.Add(request.Headers.Accept.ToString());
        HttpResponseMessage response;
        return Task.FromResult(Responses.TryGetValue(request.RequestUri.OriginalString, out response) ? response : new HttpResponseMessage(HttpStatusCode.NotFound));
    }
}
'@
      }
      $script:registryRoot='https://ghcr.io/v2/fixture/image/'
      function Add-RegistryResponse($Handler,[string]$Url,[int]$Status=200,[string]$Text='{}',[string]$Digest) {
        $response=[Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]$Status)
        $response.Content=[Net.Http.ByteArrayContent]::new([Text.Encoding]::UTF8.GetBytes($Text))
        if($Digest){[void]$response.Headers.TryAddWithoutValidation('Docker-Content-Digest',$Digest)}
        $Handler.Responses[$Url]=$response
      }
      # Index, platform manifest and configuration of one amd64 image; Case perturbs one step of the protocol.
      function New-RegistryHandler([string]$Case,[string]$Arch='amd64') {
        $handler=[QuietTestRegistryHandler]::new()
        $labels=@{'org.frenchexdev.quietcli2.inputs'=('f'*64);'org.opencontainers.image.source'=$(if($Case -ceq 'labels'){'https://example.invalid/other'}else{'https://example.invalid/source'})}
        $config=@{architecture=$Arch;os='linux';config=@{Labels=$labels}}|ConvertTo-Json -Depth 5 -Compress
        $configDigest=if($Case -ceq 'config-digest'){'sha256:nothex'}else{& $script:digestOf $config}
        $manifestDocument=[ordered]@{schemaVersion=2;mediaType=$(if($Case -ceq 'child-type'){'application/vnd.docker.distribution.manifest.v2+json'}else{'application/vnd.oci.image.manifest.v1+json'})}
        if($Case -cne 'no-config'){$manifestDocument.config=@{digest=$configDigest}}
        $manifest=$manifestDocument|ConvertTo-Json -Depth 5 -Compress
        $manifestDigest=& $script:digestOf $manifest
        $entry=@{mediaType='application/vnd.oci.image.manifest.v1+json';digest=$(if($Case -ceq 'child-digest'){'sha256:short'}else{$manifestDigest});platform=@{os='linux';architecture=$(if($Case -ceq 'platform'){'s390x'}else{$Arch})}}
        # Attestations and other operating systems share the index of a published image; only the Linux entry counts.
        $entries=switch($Case){
          'extras'{@(
            @{mediaType='application/vnd.oci.image.manifest.v1+json';digest=('sha256:'+('b'*64));platform=@{os='unknown';architecture='unknown'};annotations=@{'vnd.docker.reference.type'='attestation-manifest'}}
            $entry
            @{mediaType='application/vnd.oci.image.manifest.v1+json';digest=('sha256:'+('c'*64));platform=@{os='windows';architecture=$Arch}})}
          'ambiguous'{@($entry,$entry)}
          'empty'{@()}
          default{@($entry)}
        }
        $indexType=switch($Case){'list'{'application/vnd.docker.distribution.manifest.list.v2+json'};'index-type'{'application/unknown'};default{'application/vnd.oci.image.index.v1+json'}}
        $index=[ordered]@{schemaVersion=$(if($Case -ceq 'schema'){1}else{2});mediaType=$indexType;manifests=@($entries)}|ConvertTo-Json -Depth 6 -Compress
        $top=if($Case -ceq 'no-config'){$manifest}else{$index}
        if($Case -ceq 'depth'){
          $top=$manifest
          foreach($level in 1..5){$top=@{schemaVersion=2;mediaType='application/vnd.oci.image.index.v1+json';manifests=@(@{mediaType='application/vnd.oci.image.index.v1+json';digest=(& $script:digestOf $top);platform=@{os='linux';architecture='amd64'}})}|ConvertTo-Json -Depth 8 -Compress
            if($level -lt 5){Add-RegistryResponse $handler ($script:registryRoot+'manifests/'+(& $script:digestOf $top)) 200 $top}}
          Add-RegistryResponse $handler ($script:registryRoot+'manifests/'+(& $script:digestOf $manifest)) 200 $manifest
        }
        $tokenStatus=switch($Case){'token-denied'{401};'token-error'{500};default{200}}
        Add-RegistryResponse $handler 'https://ghcr.io/token?service=ghcr.io&scope=repository:fixture/image:pull' $tokenStatus '{"token":"registry-access"}'
        $manifestStatus=switch($Case){'manifest-missing'{404};'manifest-denied'{401};'manifest-forbidden'{403};'manifest-error'{502};default{200}}
        if($Case -ceq 'json'){$top='{'}
        # root-bytes serves a body other than the one the digest header names.
        Add-RegistryResponse $handler ($script:registryRoot+'manifests/'+('f'*64)) $manifestStatus $(if($Case -ceq 'root-bytes'){$top+' '}else{$top}) $(if($Case -ceq 'header'){'sha256:bad'}else{& $script:digestOf $top})
        if($Case -cne 'depth'){Add-RegistryResponse $handler ($script:registryRoot+'manifests/'+$manifestDigest) $(if($Case -ceq 'child-missing'){500}else{200}) $manifest}
        Add-RegistryResponse $handler ($script:registryRoot+'blobs/'+$configDigest) $(if($Case -ceq 'config-missing'){500}else{200}) $(if($Case -ceq 'config-bytes'){$config+' '}else{$config})
        $handler
      }
    }

    It 'resolves an arm64 image through a registry client of its own, which it disposes' {
      $plan=& $script:imagePlan;$plan.Architecture='arm64'
      $script:registryClient=[Net.Http.HttpClient]::new((New-RegistryHandler '' 'arm64'))
      Use-QuietTestFunctionDouble -Module $script:images -Doubles @{'New-QuietCiRegistryHttpClient'={$script:registryClient}} -Action {
        (Get-QuietCiRegistryDigest -Plan $plan -IncludeConfiguration).Architecture|Should -BeExactly 'arm64'
      }
      {$script:registryClient.GetAsync('https://ghcr.io/').GetAwaiter().GetResult()}|Should -Throw '*disposed*'
    }

    It 'creates a bounded private registry client' {
      $client=& $script:images {New-QuietCiRegistryHttpClient}
      try{
        $client.Timeout|Should -Be ([TimeSpan]::FromSeconds(45))
        $client.MaxResponseContentBufferSize|Should -Be 1MB
      }finally{$client.Dispose()}
    }

    It 'resolves the digest, then the platform manifest and its verified configuration with the workflow credential' {
      $handler=New-RegistryHandler ''
      $client=[Net.Http.HttpClient]::new($handler)
      $result=Get-QuietCiRegistryDigest -Plan (& $script:imagePlan) -Token 'fixture-credential' -Actor 'fixture' -IncludeConfiguration -HttpClient $client
      $result.Architecture|Should -BeExactly 'amd64'
      $result.Reference|Should -BeExactly ('ghcr.io/fixture/image@'+$result.Digest)
      $handler.Authorizations|Should -Be @('Basic','Bearer','Bearer','Bearer')
      $client.Dispose()
      $plain=Get-QuietCiRegistryDigest -Plan (& $script:imagePlan) -HttpClient ([Net.Http.HttpClient]::new((New-RegistryHandler '')))
      $plain|Should -Match '^sha256:[a-f0-9]{64}$'
    }

    It 'follows <Case> to the one Linux manifest of the plan architecture and fetches nothing else' -ForEach @(@{Case='list'},@{Case='extras'}) {
      $handler=New-RegistryHandler $Case
      $client=[Net.Http.HttpClient]::new($handler)
      try{$result=Get-QuietCiRegistryDigest -Plan (& $script:imagePlan) -IncludeConfiguration -HttpClient $client}finally{$client.Dispose()}
      $result.Architecture|Should -BeExactly 'amd64'
      $result.OS|Should -BeExactly 'linux'
      $handler.Requests.Count|Should -Be 4 -Because 'token, index, platform manifest and configuration only'
      @($handler.Requests|Where-Object {$_ -match '/manifests/sha256:(b{64}|c{64})'}).Count|Should -Be 0
    }

    It 'asks for image indexes and manifests of both OCI and Docker types' {
      $handler=New-RegistryHandler ''
      $client=[Net.Http.HttpClient]::new($handler)
      try{$null=Get-QuietCiRegistryDigest -Plan (& $script:imagePlan) -IncludeConfiguration -HttpClient $client}finally{$client.Dispose()}
      $accept=$handler.Accepts[1]
      foreach($type in 'application/vnd.oci.image.index.v1+json','application/vnd.docker.distribution.manifest.list.v2+json','application/vnd.oci.image.manifest.v1+json','application/vnd.docker.distribution.manifest.v2+json'){
        $accept|Should -Match ([regex]::Escape($type))
      }
    }

    It 'treats <Case> as an unavailable cache' -ForEach @(@{Case='token-denied'},@{Case='manifest-missing'},@{Case='manifest-denied'},@{Case='manifest-forbidden'}) {
      Get-QuietCiRegistryDigest -Plan (& $script:imagePlan) -IncludeConfiguration -HttpClient ([Net.Http.HttpClient]::new((New-RegistryHandler $Case)))|Should -BeNullOrEmpty
    }

    It 'refuses <Case>' -ForEach @(
      @{Case='token-error';Expected='CiRegistryTokenHttpStatus: 500'}
      @{Case='manifest-error';Expected='CiRegistryManifestHttpStatus: 502'}
      @{Case='header';Expected='CiRegistryDigestInvalid'}
      @{Case='platform';Expected='CiRegistryPlatformManifestAmbiguousOrMissing'}
      @{Case='child-digest';Expected='CiRegistryPlatformManifestDigestInvalid'}
      @{Case='child-missing';Expected='CiRegistryPlatformManifestUnavailable'}
      @{Case='child-type';Expected='CiRegistryPlatformManifestTypeMismatch'}
      @{Case='no-config';Expected='CiRegistryImageManifestInvalid'}
      @{Case='config-digest';Expected='CiRegistryConfigurationDigestInvalid'}
      @{Case='config-missing';Expected='CiRegistryConfigurationUnavailable'}
      @{Case='labels';Expected='CiRegistryImageIdentityMismatch'}
      @{Case='depth';Expected='CiRegistryIndexDepthExceeded'}
      @{Case='ambiguous';Expected='CiRegistryPlatformManifestAmbiguousOrMissing'}
      @{Case='empty';Expected='CiRegistryPlatformManifestAmbiguousOrMissing'}
      @{Case='schema';Expected='CiRegistryDocumentInvalid'}
      @{Case='index-type';Expected='CiRegistryImageManifestInvalid'}
      @{Case='root-bytes';Expected='CiRegistryDocumentIdentityInvalid'}
      @{Case='config-bytes';Expected='CiRegistryDocumentIdentityInvalid'}
      @{Case='json';Expected='*'}
    ) {
      {Get-QuietCiRegistryDigest -Plan (& $script:imagePlan) -IncludeConfiguration -HttpClient ([Net.Http.HttpClient]::new((New-RegistryHandler $Case)))}|Should -Throw $Expected
    }
  }

  Context 'BuildKit cache of a workflow checkout' {
    BeforeEach {
      $script:savedCache=@{Dir=$env:QUIETCLI_BUILDKIT_CACHE_DIR;Actions=$env:GITHUB_ACTIONS}
      $script:checkout=[IO.Path]::Combine($TestDrive,'checkout-'+[guid]::NewGuid().ToString('N'))
      [void][IO.Directory]::CreateDirectory($script:checkout)
      $env:QUIETCLI_BUILDKIT_CACHE_DIR='.cache/ci-buildkit';$env:GITHUB_ACTIONS='true'
    }
    AfterEach {$env:QUIETCLI_BUILDKIT_CACHE_DIR=$script:savedCache.Dir;$env:GITHUB_ACTIONS=$script:savedCache.Actions}

    It 'exports to a fresh directory and imports the previous cache when it has an index' {
      $first=Get-QuietCiBuildCacheOptions -Plan (& $script:imagePlan) -WorkspaceRoot $script:checkout -ContainerRuntime docker
      $first.Scope|Should -BeExactly 'fixture-image'
      $first.Arguments|Should -HaveCount 2
      $null=New-QuietTestFile ([IO.Path]::Combine($first.Source,'index.json')) '{}'
      (Get-QuietCiBuildCacheOptions -Plan (& $script:imagePlan) -WorkspaceRoot $script:checkout -ContainerRuntime docker).Arguments|Should -Contain ('type=local,src='+$first.Source)
    }

    It 'refuses <Name>' -ForEach @(
      @{Name='a cache outside the workflow checkout';Case='outside';Expected='CiBuildCacheMustBelongToWorkflowCheckout'}
      @{Name='a registry path that is not a scope';Case='scope';Expected='CiBuildCacheScopeInvalid'}
      @{Name='a linked cache directory';Case='link';Expected='CiBuildCacheLinkRejected'}
    ) {
      $plan=& $script:imagePlan
      switch($Case){
        'outside'{$env:GITHUB_ACTIONS=$null}
        'scope'{$plan.RegistryPath='Fixture/Image'}
        'link'{$target=[IO.Path]::Combine($TestDrive,'cache-target-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($target);$null=New-Item -ItemType $(if($IsWindows){'Junction'}else{'SymbolicLink'}) -Path ([IO.Path]::Combine($script:checkout,'.cache')) -Target $target}
      }
      {Get-QuietCiBuildCacheOptions -Plan $plan -WorkspaceRoot $script:checkout -ContainerRuntime docker}|Should -Throw $Expected
    }
  }

  Context 'image preparation' {
    BeforeEach {
      $script:savedEnvironment=@{}
      foreach($variable in 'GITHUB_REPOSITORY','GITHUB_REF','GITHUB_EVENT_NAME','GITHUB_ACTOR','QUIETCLI_REGISTRY_TOKEN','DOCKER_CONFIG'){$script:savedEnvironment[$variable]=[Environment]::GetEnvironmentVariable($variable)}
      $env:GITHUB_REPOSITORY='FrenchExDev2/QuietCli.PoSh';$env:GITHUB_REF='refs/heads/develop';$env:GITHUB_EVENT_NAME='push';$env:GITHUB_ACTOR='fixture-actor'
      $env:QUIETCLI_REGISTRY_TOKEN='fixture-credential';$env:DOCKER_CONFIG='previous-docker-config'
      $script:root=[IO.Path]::Combine($TestDrive,'images-'+[guid]::NewGuid().ToString('N'))
      $null=New-QuietTestFile ([IO.Path]::Combine($script:root,'build','Containerfile')) 'FROM scratch'
      $script:hostArch='amd64';$script:dockerArch=$null;$script:storedCredential=$null;$script:hostOs='linux';$script:infoOutcome='Success';$script:loginOutcome='Success';$script:cacheDigest=$null;$script:received=$true
      $script:archs=[Collections.Generic.Queue[string]]::new();$script:archs.Enqueue('amd64')
      $script:buildCache=$null;$script:contextLines=@('desktop-linux');$script:createIndex=$true
      $script:pushDigest='sha256:'+('e'*64)
      $script:native=[Collections.Generic.List[string]]::new()
      $script:nativeConfigs=[Collections.Generic.List[string]]::new()
      $script:buildDoubles=@{
        'Resolve-QuietVirtEngine'={param($ContainerRuntime,$WorkspaceRoot) $ContainerRuntime}
        'Invoke-CiProcess'={param($FilePath,$ArgumentList,$TimeoutSeconds,$State,$OnOutput,$InputText,$WorkingDirectory)
          switch($ArgumentList[0]){
            'info'{
              $text=if($FilePath -ceq 'podman'){'{"Host":{"Os":"'+$script:hostOs+'","Arch":"'+$script:hostArch+'"}}'}else{'{"OSType":"'+$script:hostOs+'","Architecture":"'+$(if($script:dockerArch){$script:dockerArch}elseif($script:hostArch -ceq 'amd64'){'x86_64'}else{'aarch64'})+'"}'}
              & $OnOutput ([pscustomobject]@{Stream='stdout';Text=$text}) $State;return [pscustomobject]@{Outcome=$script:infoOutcome}}
            'login'{
              # The engine stores the credential in the private directory, which the build must delete.
              $stored=if($ArgumentList -contains '--authfile'){$ArgumentList[[array]::IndexOf($ArgumentList,'--authfile')+1]}else{[IO.Path]::Combine($env:DOCKER_CONFIG,'config.json')}
              [IO.File]::WriteAllText($stored,'{}')
              $script:storedCredential=$stored
              foreach($index in 1..13){& $OnOutput ([pscustomobject]@{Stream='stderr';Text="attempt $index for $env:GITHUB_ACTOR with $InputText"}) $State}
              return [pscustomobject]@{Outcome=$script:loginOutcome;ExitCode=0;ElapsedMs=5}}
            'context'{foreach($line in $script:contextLines){& $OnOutput ([pscustomobject]@{Stream='stdout';Text=$line}) $State};return [pscustomobject]@{Outcome='Success'}}
          }}
        'Resolve-QuietCiImageCacheDigest'={param($Plan,$Token,$Actor,[switch]$PublishCache) $script:cacheDigest}
        'Receive-QuietCiRegistryImage'={param($Reference,$ContainerRuntime,$AuthArguments,$WorkspaceRoot,$LogPath,[switch]$PublishCache) $script:received}
        'Invoke-WorkspaceNative'={param($FilePath,$Arguments,$Root,$TimeoutSeconds,$LogPath)
          $script:native.Add($FilePath+' '+($Arguments -join ' '))
          $script:nativeConfigs.Add([string]$env:DOCKER_CONFIG)
          if($Arguments -contains '--digestfile'){[IO.File]::WriteAllText($Arguments[[array]::IndexOf($Arguments,'--digestfile')+1],$script:pushDigest)}
          if($script:buildCache -and $script:createIndex -and ($Arguments -contains 'build' -or $Arguments -contains 'buildx')){$null=New-QuietTestFile ([IO.Path]::Combine($script:buildCache.Destination,'index.json')) '{}'}}
        'Get-QuietCiLocalImageArchitecture'={param($Reference,$ContainerRuntime) $script:archs.Dequeue()}
        'Get-QuietCiBuildCacheOptions'={param($Plan,$WorkspaceRoot,$ContainerRuntime) $script:buildCache}
        'Get-QuietCiVerifiedImage'={param($Plan,$Reference,$ContainerRuntime) $script:verifiedReference=$Reference;[pscustomobject]@{Id=('sha256:'+('d'*64))}}
        'Get-QuietCiRegistryDigest'={param($Plan,$Token,$Actor) $script:pushDigest}
        'Write-Host'={param($Object)}
      }
      $script:build={param([hashtable]$Options,$Plan=(& $script:imagePlan))
        Use-QuietTestFunctionDouble -Module $script:images -Doubles $script:buildDoubles -Action {
          Invoke-QuietCiImageBuild -Plan $Plan -ContextDirectory $script:root -WorkspaceRoot $script:root -ArtifactPrefix 'fixture' @Options}}
    }
    AfterEach {foreach($variable in $script:savedEnvironment.Keys){[Environment]::SetEnvironmentVariable($variable,$script:savedEnvironment[$variable])}}

    It 'logs in, re-pulls a base stored for another architecture, builds, pushes with Podman and keeps no credential' {
      $script:archs.Clear();$script:archs.Enqueue('arm64');$script:archs.Enqueue('amd64')
      $receipt=& $script:build @{RegistryCache=$true;PublishCache=$true;ContainerRuntime='podman'}
      $receipt.Published|Should -BeTrue
      $receipt.RegistryDigest|Should -BeExactly $script:pushDigest
      @($script:native|Where-Object {$_ -like 'podman rmi --force *'}).Count|Should -Be 1
      @($script:native|Where-Object {$_ -like 'podman pull *'}).Count|Should -Be 2
      $built=@($script:native|Where-Object {$_ -like 'podman build *'})
      $built.Count|Should -Be 1
      $built[0]|Should -Match ' --pull=never --jobs 1 ' -Because 'Podman builds from the bases it just pulled, one stage at a time'
      $login=Get-Content -LiteralPath (Get-ChildItem -LiteralPath ([IO.Path]::Combine($script:root,'artifacts','ci-images')) -Recurse -Filter 'registry-login.json').FullName -Raw
      $login|Should -Not -Match 'fixture-credential'
      ($login|ConvertFrom-Json).Diagnostics.Count|Should -Be 12
      $env:QUIETCLI_REGISTRY_TOKEN|Should -BeNullOrEmpty
      @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'quietcli2-registry-*' -Directory -ErrorAction SilentlyContinue|Where-Object LastWriteTime -GT (Get-Date).AddMinutes(-1)).Count|Should -Be 0
    }

    It 'builds with the BuildKit cache, rotates it, pushes with Docker and restores DOCKER_CONFIG' {
      $cacheRoot=[IO.Path]::Combine($script:root,'.cache','ci-buildkit')
      $script:buildCache=[pscustomobject]@{Source=[IO.Path]::Combine($cacheRoot,'fixture-image');Destination=[IO.Path]::Combine($cacheRoot,'fixture-image.next');Arguments=@('--cache-to','type=local');Scope='fixture-image'}
      $null=New-QuietTestFile ([IO.Path]::Combine($script:buildCache.Source,'index.json')) 'old'
      $plan=& $script:imagePlan;$plan.ContainerfileText=$null
      $receipt=& $script:build @{RegistryCache=$true;PublishCache=$true;ContainerRuntime='docker'} $plan
      $receipt.Dockerfile|Should -BeLike '*Containerfile'
      [IO.File]::ReadAllText([IO.Path]::Combine($script:buildCache.Source,'index.json'))|Should -BeExactly '{}'
      @(Get-ChildItem -LiteralPath $cacheRoot -Directory).Count|Should -Be 1
      $script:native|Should -Contain "docker push ghcr.io/fixture/image:$('f'*64)"
      $built=@($script:native|Where-Object {$_ -like 'docker buildx *'})
      $built.Count|Should -Be 1
      $built[0]|Should -BeLike 'docker buildx build --builder desktop-linux --load *' -Because 'a cached build stays on the active Docker context'
      $built[0]|Should -Match ' --pull=false '
      $built[0]|Should -Not -Match '--jobs'
      # Docker logs in under a private configuration, builds under the caller's one (its context names the daemon),
      # pushes with the private credential, then deletes it.
      $private=[IO.Path]::GetDirectoryName($script:storedCredential)
      $private|Should -Not -BeExactly 'previous-docker-config'
      $script:nativeConfigs[$script:native.IndexOf($built[0])]|Should -BeExactly 'previous-docker-config'
      $script:nativeConfigs[$script:native.IndexOf("docker push ghcr.io/fixture/image:$('f'*64)")]|Should -BeExactly $private
      [IO.Directory]::Exists($private)|Should -BeFalse
      $env:DOCKER_CONFIG|Should -BeExactly 'previous-docker-config'
    }

    It 'emulates another architecture and moves a first BuildKit cache into place' {
      $script:hostArch='arm64'
      $env:QUIETCLI_REGISTRY_TOKEN=$null
      $cacheRoot=[IO.Path]::Combine($script:root,'.cache','ci-buildkit')
      $script:buildCache=[pscustomobject]@{Source=[IO.Path]::Combine($cacheRoot,'fixture-image');Destination=[IO.Path]::Combine($cacheRoot,'fixture-image.next');Arguments=@();Scope='fixture-image'}
      $plan=& $script:imagePlan;$plan.Base=$null
      $receipt=& $script:build @{ContainerRuntime='docker'} $plan
      $receipt.Published|Should -BeFalse
      $script:native[$script:native.Count-1]|Should -Match '--platform linux/amd64'
      [IO.File]::Exists([IO.Path]::Combine($script:buildCache.Source,'index.json'))|Should -BeTrue
    }

    It 'reads a Docker engine that names its architecture like the plan' {
      $script:dockerArch='arm64';$script:hostArch='arm64'
      $script:archs.Clear();$script:archs.Enqueue('arm64')
      $plan=& $script:imagePlan;$plan.Architecture='arm64'
      $receipt=& $script:build @{ContainerRuntime='docker'} $plan
      $script:native[$script:native.Count-1]|Should -Not -Match '--platform'
      $receipt.Published|Should -BeFalse
    }

    It 'creates the credential directory with the file mode of the platform it believes it runs on' {
      $script:otherPlatform=if($IsWindows){'Linux'}else{'Windows'}
      $run={Invoke-QuietTestAsPlatform -Module $script:images -Platform $script:otherPlatform -ScriptBlock {& $script:build @{RegistryCache=$true;PublishCache=$true;ContainerRuntime='podman'}}}
      # Windows refuses a Unix file mode, which the build then reports; elsewhere the Windows branch simply succeeds.
      if($IsWindows){$run|Should -Throw}else{(& $run).Published|Should -BeTrue}
    }

    It 'uses a cached image after logging in to read it, and returns nothing for an unavailable cache-only image' {
      $script:cacheDigest='sha256:'+('a'*64)
      $plan=& $script:imagePlan;$plan.PSObject.Properties.Remove('Dockerfile')
      $receipt=& $script:build @{RegistryCache=$true;ContainerRuntime='docker'} $plan
      $receipt.CacheHit|Should -BeTrue
      $receipt.Dockerfile|Should -BeNullOrEmpty
      [IO.File]::Exists($script:storedCredential)|Should -BeFalse
      (& $script:build @{RegistryCache=$true;ContainerRuntime='docker'}).Dockerfile|Should -BeExactly 'build/Containerfile'
      $script:verifiedReference|Should -BeExactly ('ghcr.io/fixture/image@'+$script:cacheDigest)
      $env:QUIETCLI_REGISTRY_TOKEN='fixture-credential'
      $script:received=$false
      & $script:build @{RegistryCache=$true;CacheOnly=$true;ContainerRuntime='docker'}|Should -BeNullOrEmpty
      $script:cacheDigest=$null
      & $script:build @{RegistryCache=$true;CacheOnly=$true;ContainerRuntime='docker'}|Should -BeNullOrEmpty
    }

    It 'refuses <Name>' -ForEach @(
      @{Name='an unreadable engine';Case='info';Expected='PodmanHostInfoUnavailable'}
      @{Name='an engine that is not Linux';Case='os';Expected='NativeLinuxImageBuildRequired'}
      @{Name='publication from an emulated build';Case='emulated';Expected='NativeLinuxImageBuildRequired'}
      @{Name='publication from a pull request';Case='event';Expected='CiImagePublicationNotAuthorizedForThisEvent'}
      @{Name='a failed registry login';Case='login';Expected='CiRegistryLoginFailed'}
      @{Name='a base that stays on another architecture';Case='base';Expected='CiImageBaseArchitectureCacheCollision: expected amd64, got arm64*'}
      @{Name='publication without a credential';Case='credential';Expected='CiRegistryCredentialMissing'}
      @{Name='a push receipt without a digest';Case='receipt';Expected='CiImagePushReceiptInvalid'}
      @{Name='a Docker context it cannot read';Case='context';Expected='CiDockerContextUnavailable'}
      @{Name='a BuildKit cache that was not exported';Case='export';Expected='CiBuildCacheExportMissing'}
    ) {
      $options=@{RegistryCache=$true;PublishCache=$true;ContainerRuntime='docker'}
      switch($Case){
        'info'{$script:infoOutcome='Failed'}
        'os'{$script:hostOs='windows'}
        'emulated'{$script:hostArch='arm64'}
        'event'{$env:GITHUB_EVENT_NAME='pull_request'}
        'login'{$script:loginOutcome='Failed'}
        'base'{$script:archs.Clear();$script:archs.Enqueue('arm64');$script:archs.Enqueue('arm64')}
        'credential'{$env:QUIETCLI_REGISTRY_TOKEN=$null}
        'receipt'{$script:pushDigest='not-a-digest'}
        'context'{$script:contextLines=@();$script:buildCache=[pscustomobject]@{Source='s';Destination='d';Arguments=@()};$options=@{ContainerRuntime='docker'}}
        'export'{$script:createIndex=$false;$script:buildCache=[pscustomobject]@{Source=[IO.Path]::Combine($script:root,'s');Destination=[IO.Path]::Combine($script:root,'d');Arguments=@()};$options=@{ContainerRuntime='docker'}}
      }
      {& $script:build $options}|Should -Throw $Expected
      $env:DOCKER_CONFIG|Should -BeExactly 'previous-docker-config'
    }
  }

  Context 'image bundle export' {
    BeforeEach {
      $script:bundle=[IO.Path]::Combine($TestDrive,'bundle-'+[guid]::NewGuid().ToString('N'))
      $script:tagged=[Collections.Generic.List[string]]::new()
      $script:bundleDoubles=@{'Invoke-WorkspaceNative'={param($FilePath,$Arguments,$Root,$TimeoutSeconds)
          $script:tagged.Add($Arguments -join ' ')
          if($Arguments[1] -ceq 'save'){[IO.File]::WriteAllText($Arguments[3],'images')}}}
      $script:receiptOf={param([string]$Fingerprint,[string]$Rid='linux-x64') [pscustomobject]@{RuntimeIdentifier=$Rid;Fingerprint=$Fingerprint;Image=('sha256:'+('d'*64))}}
    }

    It 'tags and saves each verified image with the archive hash' {
      Use-QuietTestFunctionDouble -Module $script:images -Doubles $script:bundleDoubles -Action {
        Export-QuietCiImageBundle -WorkspaceRoot $TestDrive -RuntimeIdentifier linux-x64 -Directory $script:bundle -Revision ('1'*40) -RunId 7 -Receipts @((& $script:receiptOf ('a'*64)),(& $script:receiptOf ('b'*64)))
      }
      $script:tagged[0]|Should -BeExactly ("image tag sha256:$('d'*64) quietcli-ci-transfer:"+('a'*64))
      $receipt=Get-Content -LiteralPath ([IO.Path]::Combine($script:bundle,'bundle.json')) -Raw|ConvertFrom-Json
      $receipt.Fingerprints|Should -Be @(('a'*64),('b'*64))
      $receipt.ArchiveSha256|Should -BeExactly (Get-FileHash -LiteralPath ([IO.Path]::Combine($script:bundle,'images.tar'))).Hash
    }

    It 'refuses <Name>' -ForEach @(
      @{Name='a receipt from another target';Receipts={@(& $script:receiptOf ('a'*64) 'linux-arm64')};Expected='CiImageBundleProducerReceiptInvalid'}
      @{Name='a duplicated fingerprint';Receipts={@((& $script:receiptOf ('a'*64)),(& $script:receiptOf ('a'*64)))};Expected='CiImageBundleProducerReceiptInvalid'}
      @{Name='no image';Receipts={@()};Expected='CiImageBundleEmpty'}
    ) {
      $receipts=& $Receipts
      Use-QuietTestFunctionDouble -Module $script:images -Doubles $script:bundleDoubles -Action {
        {Export-QuietCiImageBundle -WorkspaceRoot $TestDrive -RuntimeIdentifier linux-x64 -Directory $script:bundle -Revision ('1'*40) -RunId 7 -Receipts $receipts}|Should -Throw $Expected
      }
    }
  }
}
