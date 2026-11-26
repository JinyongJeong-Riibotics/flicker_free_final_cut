#!/usr/bin/env python3
"""Author a minimal Motion effect document from interoperable OZML fields.

This does not read or copy an existing vendor template. Validate the generated
document in Motion/Final Cut Pro before shipping it to other users.
"""
from pathlib import Path
import xml.etree.ElementTree as E

root=E.Element('ozml',version='5.11')
def node(parent,tag,text=None,**attrs):
    item=E.SubElement(parent,tag,{k:str(v) for k,v in attrs.items()})
    if text is not None: item.text=str(text)
    return item
node(root,'displayversion','5.4.6')
for ident,uid,description in [
    (1,'46c844a813d311d8a438000a95af9f7e','Channel'),
    (2,'65cb4dc9d4504fa281921f5f751fba06','Widget'),
    (3,'66fc0d6af6a911d6a7a7000393670732','Image'),
    (4,'7d468273c013498e9806a0d7bc32fddf','Project'),
    (5,'dbca752470fd11d7980100039389b702','Channel'),
    (6,'deca4859b16011d7a12d0003936f6f92','ProPlugin Filter')]:
    factory=node(root,'factory',id=ident,uuid=uid)
    node(factory,'description',description)
    node(factory,'manufacturer','Apple')
    node(factory,'version',1)
node(node(root,'template'),'flags',1)
node(root,'description','Independent temporal exposure and rolling-band correction')
scene=node(root,'scene')
settings=node(scene,'sceneSettings')
for key,value in dict(width=3840,height=2160,duration=18000,shouldOverrideFCDuration=0,
    frameRate=30,NTSC=0,channels=4,pixelAspectRatio=1,fieldRenderingMode=0,
    backgroundMode=0,parameterColorSpaceID=3,savePreviewMovie=0).items(): node(settings,key,value)
node(settings,'backgroundColor',red=0,green=0,blue=0,alpha=0)
published=node(scene,'publishSettings')
node(published,'version',2)
for ident,label in enumerate(['Strength','Time Radius','Step','Motion Sensitivity',
    'Maximum Gain','Scene Cut Threshold','Rolling Bands','Band Smoothing'],1):
    node(published,'target',object=1004,channel=f'./{ident}',name=label)
node(scene,'currentFrame','0 30 1 0')
node(scene,'currentObject',1004)
node(scene,'activeLayer',1001)
for tag in ('timeRange','playRange'): node(scene,tag,offset='0 30 1 0',duration='18000 30 1 0')
node(scene,'flags',1)
node(scene,'audioTracks',0)
node(scene,'timemarkerset')
def timing(parent): node(parent,'timing',**{'in':'0 30 1 0','out':'17999 30 1 0','offset':'0 30 1 0'})
def param(parent,name,ident,value=None,flags='8589938704'):
    attrs=dict(name=name,id=ident,flags=flags)
    if value is not None: attrs.update(default=value,value=value)
    return node(parent,'parameter',**attrs)
project=node(scene,'scenenode',name='Project',id=1000,factoryID=4,version=5)
widget=node(project,'scenenode',name='Widget',id=1007,factoryID=2,version=5)
node(widget,'flags',0)
node(widget,'timing',**{'in':'0 1 1 0','out':'-1 30 1 0','offset':'0 1 1 0'})
node(widget,'baseFlags',16)
param(widget,'Properties',1)
obj=param(widget,'Object',2)
param(obj,'Options',103,flags='8589938688')
param(obj,'Hidden',102,1,'8589934608')
param(obj,'Snapshots',101,flags='8589938706')
param(obj,'Widget',100,3840/2160,'8589934608')
node(project,'flags',0)
node(project,'timing',**{'in':'0 1 1 0','out':'-1 30 1 0','offset':'0 1 1 0'})
node(project,'baseFlags',16)
param(project,'Properties',1); param(project,'Object',2)
group=node(scene,'layer',name='Clear Flicker',id=1001)
source=node(group,'scenenode',name='Effect Source',id=1002,factoryID=3,version=5)
node(source,'validTracks',1); node(source,'aspectRatio',0)
node(source,'flags',0); timing(source); node(source,'baseFlags',524304)
properties=param(source,'Properties',1)
media=param(properties,'Media',324)
param(media,'Source Media',300,1005,'81621221392')
param(media,'Source Media',325,flags='8590000146')
param(properties,'Page Number',301,1,'8589934610')
param(properties,'Retime Value',304,1,'8590066066')
param(properties,'Retime Value Cache',319,1,'8590065810')
obj=param(source,'Object',2)
for name,ident,value,flags in [('Drop Zone',311,1,'8589934738'),('Drop Zone Type',321,3,'8590000146'),
    ('Fill Opaque',328,0,'8606711824'),('Width',313,3840,'8589934610'),('Height',314,2160,'8589934610')]:
    param(obj,name,ident,value,flags)
effect=node(source,'filter',name='Clear Flicker',id=1004,factoryID=6,
    pluginUUID='B64799C2-F98A-48B2-BC96-CF434C6F4D11',pluginVersion=1,
    pluginName='Clear Flicker',pluginDynamicParams=0)
timing(effect); node(effect,'baseFlags',8589934608)
node(group,'aspectRatio',1); node(group,'flags',0); timing(group); node(group,'baseFlags',524304)
param(group,'Properties',1)
obj=param(group,'Object',2)
param(obj,'Fixed Width',302,3840,'12884901908')
param(obj,'Fixed Height',303,2160,'12884901908')
footage=node(scene,'footage',name='Effect Input',id=1006)
clip=node(footage,'clip',name='Effect Source',id=1005)
node(clip,'pathURL','Drop Zone.tiff')
node(clip,'missingWidth',3840); node(clip,'missingHeight',2160)
node(clip,'missingDuration',1/30); node(clip,'creationDuration',1)
node(clip,'mediaID'); node(clip,'flags',0)
node(clip,'timing',**{'in':'0 30 1 0','out':'0 30 1 0','offset':'0 30 1 0'})
node(clip,'baseFlags',524304)
param(clip,'Properties',1)
clipobj=param(clip,'Object',2)
param(clipobj,'Pixel Aspect Ratio',104,1,'12884901888')
param(clipobj,'Frame Rate',107,30,'8589934592')
param(clipobj,'Fixed Width',114,3840,'12884901888')
param(clipobj,'Fixed Height',115,2160,'12884901888')
param(clipobj,'Missing Is Still',128,1,'8589934610')
node(footage,'flags',0); timing(footage); node(footage,'baseFlags',524304)
# OZML object IDs share an object registry. Keep authored IDs outside the
# reserved low-number range; parameter/factory IDs have separate namespaces.
for element in scene.iter():
    if element.tag in ('scenenode','layer','footage','clip','filter'):
        element.set('id',str(int(element.get('id'))+9000))
    if element.tag=='target': element.set('object',str(int(element.get('object'))+9000))
    if element.tag=='parameter' and element.get('name')=='Source Media' and element.get('id')=='300':
        for attribute in ('default','value'): element.set(attribute,str(int(element.get(attribute))+9000))
    if element.tag in ('currentObject','activeLayer'): element.text=str(int(element.text)+9000)
E.indent(root,space='  ')
path=Path(__file__).resolve().parent.parent/'resources'/'Clear Flicker.moef'
path.write_text('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE ozxmlscene>\n'+E.tostring(root,encoding='unicode')+'\n')
print(path)
