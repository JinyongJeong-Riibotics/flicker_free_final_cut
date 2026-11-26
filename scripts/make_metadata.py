#!/usr/bin/env python3
"""Generate our own bundle metadata; no vendor bundle is read or modified."""
import pathlib
import plistlib
import sys

root = pathlib.Path(sys.argv[1])
app = root / 'Clear Flicker.app' / 'Contents'
plugin = app / 'PlugIns' / 'ClearFlicker.pluginkit' / 'Contents'
base = dict(CFBundleInfoDictionaryVersion='6.0', CFBundleShortVersionString='0.1.0',
            CFBundleVersion='1', CFBundleDevelopmentRegion='en', LSMinimumSystemVersion='13.0')
wrapper = dict(base, CFBundleIdentifier='com.local.clearflicker', CFBundleExecutable='ClearFlickerApp',
               CFBundleName='Clear Flicker', CFBundlePackageType='APPL', NSPrincipalClass='NSApplication',
               NSHighResolutionCapable=True)
group = 'D5840286-D3D3-4C5A-B14D-47559AE6B722'
effect = dict(base, CFBundleIdentifier='com.local.clearflicker.effect', CFBundleExecutable='ClearFlicker',
              CFBundleName='Clear Flicker', CFBundlePackageType='XPC!',
              PlugInKit={'Attributes': {'com.apple.protocol':'FxPlug','com.apple.version':'1.1'},
                         'PrincipalClass':'FxPrincipal','Protocol':'PROXPCProtocol',
                         'Subsystems':['NSViewService_PKSubsystem']},
              XPCService={'ServiceType':'Application','JoinExistingSession':True,
                          'RunLoopType':'_NSApplicationMain','_AdditionalSubServices':{'viewbridge':True}},
              ProPlugDictionaryVersion='1.0', ProPlugDynamicRegistration=False,
              ProPlugPlugInGroupList=[{'groupName':'Clear Flicker','uuid':group}],
              ProPlugPlugInList=[{'className':'CFClearFlicker','displayName':'Clear Flicker',
                  'group':group,'infoString':'Independent temporal exposure and rolling-band correction',
                  'protocolNames':['FxFilter'],'uuid':'B64799C2-F98A-48B2-BC96-CF434C6F4D11','version':'1'}])
for folder, value in [(app,wrapper),(plugin,effect)]:
    (folder/'MacOS').mkdir(parents=True,exist_ok=True)
    (folder/'Resources').mkdir(exist_ok=True)
    with (folder/'Info.plist').open('wb') as f: plistlib.dump(value,f)
print(root/'Clear Flicker.app')
