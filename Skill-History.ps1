[CmdletBinding(DefaultParameterSetName='List')]
param(
 [switch]$Recommended,
 [Parameter(ParameterSetName='List')][switch]$List,
 [Parameter(Mandatory,ParameterSetName='Save')][switch]$Save,
 [Parameter(Mandatory,ParameterSetName='Restore')][ValidateRange(1,2147483647)][int]$Restore,
 [Parameter(ParameterSetName='Restore')][ValidatePattern('^[\p{L}\p{N}][\p{L}\p{N}._ -]*$')][string]$Skill
)
. "$PSScriptRoot\core\agent\config.ps1"
$values=@($PSCmdlet.ParameterSetName.ToLowerInvariant())
if ($Restore){ $values+=@('--version',"$Restore"); if($Skill){$values+=@('--skill',$Skill)} }
Invoke-StackLinux history $values
