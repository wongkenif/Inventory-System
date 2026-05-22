param(
    [int]$Port = 8080
)

$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$PublicRoot = Join-Path $Root "public"
$DataPath = Join-Path $Root "data\inventory.json"

function Ensure-DataFile {
    if (-not (Test-Path $DataPath)) {
        $seed = @{
            items = @(
                @{
                    id = "HW-1001"
                    name = "Wireless Microphone Kit"
                    category = "Audio"
                    serialNumber = "MIC-2026-001"
                    location = "AV Cabinet"
                    notes = "Includes receiver and charging cable."
                    loan = $null
                    history = @()
                },
                @{
                    id = "HW-1002"
                    name = "Dell Latitude Laptop"
                    category = "Laptop"
                    serialNumber = "DL-LAT-8891"
                    location = "IT Room"
                    notes = "Windows 11, power adapter included."
                    loan = @{
                        borrower = "Sample User"
                        department = "Training"
                        loanedAt = (Get-Date).AddDays(-3).ToString("yyyy-MM-dd")
                        dueAt = (Get-Date).AddDays(4).ToString("yyyy-MM-dd")
                        purpose = "Workshop setup"
                    }
                    history = @()
                }
            )
        }

        $seed | ConvertTo-Json -Depth 10 | Set-Content -Path $DataPath -Encoding UTF8
    }
}

function Read-Inventory {
    Ensure-DataFile
    $content = Get-Content -Path $DataPath -Raw
    if ([string]::IsNullOrWhiteSpace($content)) {
        return @{ items = @() }
    }

    return $content | ConvertFrom-Json
}

function Save-Inventory($Inventory) {
    $Inventory | ConvertTo-Json -Depth 10 | Set-Content -Path $DataPath -Encoding UTF8
}

function Get-StatusText($StatusCode) {
    switch ($StatusCode) {
        200 { "OK" }
        201 { "Created" }
        400 { "Bad Request" }
        404 { "Not Found" }
        500 { "Internal Server Error" }
        default { "OK" }
    }
}

function Send-Response($Stream, $StatusCode, $ContentType, [byte[]]$Body) {
    $statusText = Get-StatusText $StatusCode
    $headers = @(
        "HTTP/1.1 $StatusCode $statusText",
        "Content-Type: $ContentType",
        "Content-Length: $($Body.Length)",
        "Access-Control-Allow-Origin: *",
        "Connection: close",
        "",
        ""
    ) -join "`r`n"

    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($headers)
    $Stream.Write($headerBytes, 0, $headerBytes.Length)
    $Stream.Write($Body, 0, $Body.Length)
}

function Send-Json($Stream, $StatusCode, $Payload) {
    $json = $Payload | ConvertTo-Json -Depth 10
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    Send-Response $Stream $StatusCode "application/json; charset=utf-8" $bytes
}

function Send-Text($Stream, $StatusCode, $Text) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    Send-Response $Stream $StatusCode "text/plain; charset=utf-8" $bytes
}

function Get-ContentType($Path) {
    switch ([System.IO.Path]::GetExtension($Path).ToLowerInvariant()) {
        ".html" { "text/html; charset=utf-8" }
        ".css" { "text/css; charset=utf-8" }
        ".js" { "application/javascript; charset=utf-8" }
        ".json" { "application/json; charset=utf-8" }
        ".svg" { "image/svg+xml" }
        default { "application/octet-stream" }
    }
}

function Send-Static($Stream, $RelativePath) {
    if ([string]::IsNullOrWhiteSpace($RelativePath) -or $RelativePath -eq "/") {
        $RelativePath = "/index.html"
    }

    $cleanPath = [System.Uri]::UnescapeDataString($RelativePath.TrimStart("/")) -replace "/", [System.IO.Path]::DirectorySeparatorChar
    $target = [System.IO.Path]::GetFullPath((Join-Path $PublicRoot $cleanPath))
    $publicFull = [System.IO.Path]::GetFullPath($PublicRoot)

    if (-not $target.StartsWith($publicFull) -or -not (Test-Path $target -PathType Leaf)) {
        Send-Text $Stream 404 "Not found"
        return
    }

    $bytes = [System.IO.File]::ReadAllBytes($target)
    Send-Response $Stream 200 (Get-ContentType $target) $bytes
}

function New-ItemId {
    return "HW-" + (Get-Date -Format "yyyyMMddHHmmssfff")
}

function Get-RouteParts($Path) {
    return @($Path.Trim("/") -split "/" | Where-Object { $_ -ne "" })
}

function Read-Request($Stream) {
    $buffer = New-Object byte[] 8192
    $memory = [System.IO.MemoryStream]::new()

    do {
        $read = $Stream.Read($buffer, 0, $buffer.Length)
        if ($read -le 0) { break }
        $memory.Write($buffer, 0, $read)
        $text = [System.Text.Encoding]::UTF8.GetString($memory.ToArray())
        $headerEnd = $text.IndexOf("`r`n`r`n")
    } while ($headerEnd -lt 0)

    if ($memory.Length -eq 0) { return $null }

    $raw = [System.Text.Encoding]::UTF8.GetString($memory.ToArray())
    $headerEnd = $raw.IndexOf("`r`n`r`n")
    if ($headerEnd -lt 0) { return $null }

    $headerText = $raw.Substring(0, $headerEnd)
    $lines = $headerText -split "`r`n"
    $requestLine = $lines[0] -split " "
    $headers = @{}

    foreach ($line in $lines[1..($lines.Length - 1)]) {
        $colon = $line.IndexOf(":")
        if ($colon -gt 0) {
            $headers[$line.Substring(0, $colon).ToLowerInvariant()] = $line.Substring($colon + 1).Trim()
        }
    }

    $contentLength = 0
    if ($headers.ContainsKey("content-length")) {
        [void][int]::TryParse($headers["content-length"], [ref]$contentLength)
    }

    $headerBytesLength = [System.Text.Encoding]::UTF8.GetByteCount($raw.Substring(0, $headerEnd + 4))
    while (($memory.Length - $headerBytesLength) -lt $contentLength) {
        $read = $Stream.Read($buffer, 0, $buffer.Length)
        if ($read -le 0) { break }
        $memory.Write($buffer, 0, $read)
    }

    $allBytes = $memory.ToArray()
    $bodyBytes = New-Object byte[] ([Math]::Max(0, $allBytes.Length - $headerBytesLength))
    if ($bodyBytes.Length -gt 0) {
        [Array]::Copy($allBytes, $headerBytesLength, $bodyBytes, 0, $bodyBytes.Length)
    }

    $rawPath = $requestLine[1]
    if ($rawPath.StartsWith("http://") -or $rawPath.StartsWith("https://")) {
        $rawPath = ([System.Uri]$rawPath).AbsolutePath
    }
    else {
        $rawPath = ($rawPath -split "\?")[0]
    }

    return @{
        Method = $requestLine[0].ToUpperInvariant()
        Path = $rawPath
        Body = [System.Text.Encoding]::UTF8.GetString($bodyBytes)
    }
}

function Read-BodyJson($Body) {
    if ([string]::IsNullOrWhiteSpace($Body)) {
        return @{}
    }

    return $Body | ConvertFrom-Json
}

function Handle-Api($Stream, $Request) {
    $path = $Request.Path
    $method = $Request.Method
    $parts = Get-RouteParts $path
    $inventory = Read-Inventory

    if ($method -eq "GET" -and $path -eq "/api/items") {
        Send-Json $Stream 200 $inventory
        return
    }

    if ($method -eq "POST" -and $path -eq "/api/items") {
        $body = Read-BodyJson $Request.Body
        $item = [ordered]@{
            id = New-ItemId
            name = [string]$body.name
            category = [string]$body.category
            serialNumber = [string]$body.serialNumber
            location = [string]$body.location
            notes = [string]$body.notes
            loan = $null
            history = @()
        }
        $inventory.items = @($inventory.items) + @($item)
        Save-Inventory $inventory
        Send-Json $Stream 201 $item
        return
    }

    if ($parts.Count -eq 4 -and $parts[0] -eq "api" -and $parts[1] -eq "items") {
        $id = [System.Uri]::UnescapeDataString($parts[2])
        $action = $parts[3]
        $item = @($inventory.items | Where-Object { $_.id -eq $id } | Select-Object -First 1)

        if (-not $item) {
            Send-Json $Stream 404 @{ error = "Item not found" }
            return
        }

        if ($method -eq "POST" -and $action -eq "loan") {
            $body = Read-BodyJson $Request.Body
            $item.loan = [ordered]@{
                borrower = [string]$body.borrower
                department = [string]$body.department
                loanedAt = [string]$body.loanedAt
                dueAt = [string]$body.dueAt
                purpose = [string]$body.purpose
            }
            Save-Inventory $inventory
            Send-Json $Stream 200 $item
            return
        }

        if ($method -eq "POST" -and $action -eq "return") {
            if ($item.loan) {
                $record = [ordered]@{
                    borrower = $item.loan.borrower
                    department = $item.loan.department
                    loanedAt = $item.loan.loanedAt
                    dueAt = $item.loan.dueAt
                    purpose = $item.loan.purpose
                    returnedAt = (Get-Date).ToString("yyyy-MM-dd")
                }
                $item.history = @($item.history) + @($record)
                $item.loan = $null
                Save-Inventory $inventory
            }
            Send-Json $Stream 200 $item
            return
        }
    }

    Send-Json $Stream 404 @{ error = "API route not found" }
}

Ensure-DataFile

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
$listener.Start()

Write-Host "Inventory system running at http://localhost:$Port/"
Write-Host "Press Ctrl+C to stop."

try {
    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            $stream = $client.GetStream()
            $request = Read-Request $stream
            if ($null -eq $request) {
                continue
            }

            try {
                if ($request.Path -like "/api/*") {
                    Handle-Api $stream $request
                }
                else {
                    Send-Static $stream $request.Path
                }
            }
            catch {
                Send-Json $stream 500 @{ error = $_.Exception.Message }
            }
        }
        finally {
            $client.Close()
        }
    }
}
finally {
    $listener.Stop()
}
