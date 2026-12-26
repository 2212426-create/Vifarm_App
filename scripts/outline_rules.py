from pathlib import Path
import json
r=Path(__file__).resolve().parents[1]
p=r/'firebase/database.rules.json';j=json.loads(p.read_text(encoding='utf8'))
prefix=j['rules']['Chats']['$roomId']['$messageId']['.write'].split(' && !data.exists()')[0]
prefix=prefix.replace('$roomId', "newData.child('roomId').val()")
proof="newData.parent().parent().child('Chats').child(newData.child('roomId').val()).child(newData.child('messageId').val())"
j['rules']['chat_delivery_events']={'.indexOn':['status'],'$eventId':{
 '.read':False,
 '.write':prefix+" && !data.exists() && newData.exists() && newData.child('actorUid').val() == auth.uid && newData.child('messageId').val() == $eventId && newData.child('status').val() == 'pending' && newData.child('createdAt').val() == now && "+proof+".child('senderId').val() == auth.uid && !root.child('Chats').child(newData.child('roomId').val()).child(newData.child('messageId').val()).exists()",
 '.validate':"newData.hasChildren(['roomId','messageId','actorUid','status','createdAt'])",
 'roomId':{'.validate':"newData.isString() && newData.val().length <= 300"},
 'messageId':{'.validate':"newData.isString() && newData.val().length <= 128"},
 'actorUid':{'.validate':"newData.isString() && newData.val().length <= 128"},
 'status':{'.validate':"newData.val() == 'pending'"},
 'createdAt':{'.validate':"newData.isNumber() && newData.val() == now"},
 '$other':{'.validate':False}}}
p.write_text(json.dumps(j,indent=2)+'\n',encoding='utf8')
