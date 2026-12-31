begin;
set local lock_timeout = '3s';

-- Fixed catalogue values in Stars. The fee is recalculated in thirds at settlement.
create table shadrop_internal.change_prizes (
 slug text not null, rub integer not null check(rub in (10,25,45,70,99)),
 slot integer not null check(slot between 0 and 60), code text not null, worth integer not null check(worth>0),
 primary key (slug,slot), unique(slug,code), check(slug='change'||rub),
 check(case when slot<5 then worth=(array[1,2,3,5,10])[slot+1] and code='stars_'||worth
            when slot<16 then left(code,5)='base_' and worth between 15 and 100
            else left(code,4)='nft_' and worth>100 end)
);
revoke all on shadrop_internal.change_prizes from public,anon,authenticated;
insert into shadrop_internal.change_prizes(slug,rub,slot,code,worth) values
('change10',10,0,'stars_1',1),
('change10',10,1,'stars_2',2),
('change10',10,2,'stars_3',3),
('change10',10,3,'stars_5',5),
('change10',10,4,'stars_10',10),
('change10',10,5,'base_5170233102089322756',15),
('change10',10,6,'base_5170145012310081615',15),
('change10',10,7,'base_5168103777563050263',25),
('change10',10,8,'base_5170250947678437525',25),
('change10',10,9,'base_5170144170496491616',50),
('change10',10,10,'base_5170564780938756245',50),
('change10',10,11,'base_6028601630662853006',50),
('change10',10,12,'base_5170314324215857265',50),
('change10',10,13,'base_5170521118301225164',100),
('change10',10,14,'base_5170690322832818290',100),
('change10',10,15,'base_5168043875654172773',100),
('change10',10,16,'nft_5933543975653737112_5188367828402598047',426),
('change10',10,17,'nft_6023679164349940429_5379928785757959372',430),
('change10',10,18,'nft_5963238670868677492_5438285451301522865',454),
('change10',10,19,'nft_6023752243218481939_5255970166965035482',462),
('change10',10,20,'nft_5830340739074097859_5208502995863503931',481),
('change10',10,21,'nft_5773668482394620318_5195250328810842723',482),
('change10',10,22,'nft_5832644211639321671_5217822452125567382',482),
('change10',10,23,'nft_6003767644426076664_5339227751515710159',482),
('change10',10,24,'nft_5900177027566142759_5350403234945070109',482),
('change10',10,25,'nft_5936017773737018241_5231351826741223455',482),
('change10',10,26,'nft_6023679164349940429_5314464945771932509',482),
('change10',10,27,'nft_5832644211639321671_5420570072710155956',482),
('change10',10,28,'nft_5825801628657124140_5431873417315901077',482),
('change10',10,29,'nft_5886756255493523118_5253981081710926902',482),
('change10',10,30,'nft_6023752243218481939_5256139800993358129',482),
('change10',10,31,'nft_6023917088358269866_5397743893489937399',482),
('change10',10,32,'nft_5913442287462908725_5429620621069805954',482),
('change10',10,33,'nft_5825801628657124140_5431744052900947644',482),
('change10',10,34,'nft_6005564615793050414_5370704325582557953',482),
('change10',10,35,'nft_5913351908466098791_5190578903336395995',482),
('change10',10,36,'nft_5913442287462908725_5431752462446910820',482),
('change10',10,37,'nft_5170594532177215681_5226934878079052543',482),
('change10',10,38,'nft_5783075783622787539_5420468891870586289',482),
('change10',10,39,'nft_6028426950047957932_5226896442416718465',482),
('change10',10,40,'nft_6003735372041814769_5357426610280624516',482),
('change10',10,41,'nft_5913442287462908725_5429153208368914996',482),
('change10',10,42,'nft_6028426950047957932_5213213084633555915',482),
('change10',10,43,'nft_6005564615793050414_5355098063696332608',482),
('change10',10,44,'nft_5983259145522906006_5334755449315025108',516),
('change10',10,45,'nft_5782988952268964995_5233688323309985865',544),
('change10',10,46,'nft_5935877878062253519_5391254816380975948',550),
('change10',10,47,'nft_6001538689543439169_5222185511833068409',550),
('change10',10,48,'nft_6005564615793050414_5381933118145991257',550),
('change10',10,49,'nft_6006064678835323371_5332544906957192396',550),
('change10',10,50,'nft_5782988952268964995_5233291653015432639',550),
('change10',10,51,'nft_5821205665758053411_5422867970407818514',550),
('change10',10,52,'nft_5898012527257715797_5307542725506140163',550),
('change10',10,53,'nft_5960747083030856414_5260630550078584622',573),
('change10',10,54,'nft_6003456431095808759_5372976453476449440',585),
('change10',10,55,'nft_5998981470310368313_5204291943638529197',591),
('change10',10,56,'nft_5821205665758053411_5224604557673262155',605),
('change10',10,57,'nft_6028283532500009446_5242586065323193199',611),
('change10',10,58,'nft_5915733223018594841_5235821122464804004',1169),
('change10',10,59,'nft_5872744075014177223_5285455091682288430',1270),
('change10',10,60,'nft_5830340739074097859_5208862501806053395',1307),
('change25',25,0,'stars_1',1),
('change25',25,1,'stars_2',2),
('change25',25,2,'stars_3',3),
('change25',25,3,'stars_5',5),
('change25',25,4,'stars_10',10),
('change25',25,5,'base_5170233102089322756',15),
('change25',25,6,'base_5170145012310081615',15),
('change25',25,7,'base_5168103777563050263',25),
('change25',25,8,'base_5170250947678437525',25),
('change25',25,9,'base_5170144170496491616',50),
('change25',25,10,'base_5170564780938756245',50),
('change25',25,11,'base_6028601630662853006',50),
('change25',25,12,'base_5170314324215857265',50),
('change25',25,13,'base_5170521118301225164',100),
('change25',25,14,'base_5170690322832818290',100),
('change25',25,15,'base_5168043875654172773',100),
('change25',25,16,'nft_5898012527257715797_5215435154683631300',414),
('change25',25,17,'nft_5898012527257715797_5283120304510505539',421),
('change25',25,18,'nft_5832644211639321671_5242207266387561176',423),
('change25',25,19,'nft_5999277561060787166_5407068207360021216',433),
('change25',25,20,'nft_6005659564635063386_5427170209083451276',456),
('change25',25,21,'nft_6005564615793050414_5370623451348367013',478),
('change25',25,22,'nft_6023752243218481939_5327817702742452599',478),
('change25',25,23,'nft_5900177027566142759_5359285588090451565',481),
('change25',25,24,'nft_5825895989088617224_5228721605949021660',482),
('change25',25,25,'nft_5933590374185435592_5226718506216614333',482),
('change25',25,26,'nft_5933590374185435592_5422553428477897106',482),
('change25',25,27,'nft_5170594532177215681_5393451821001892023',482),
('change25',25,28,'nft_5170594532177215681_5386843094693995053',482),
('change25',25,29,'nft_5782984811920491178_5215316763910104601',482),
('change25',25,30,'nft_5830340739074097859_5206370497356402310',482),
('change25',25,31,'nft_5832644211639321671_5213092898563722066',482),
('change25',25,32,'nft_6003373314888696650_5305573663389545694',482),
('change25',25,33,'nft_6003767644426076664_5323758773964138364',482),
('change25',25,34,'nft_6023679164349940429_5370856324475154443',482),
('change25',25,35,'nft_6003767644426076664_5328215090296544101',482),
('change25',25,36,'nft_6028426950047957932_5215525473550889031',482),
('change25',25,37,'nft_5983484377902875708_5233260175200119619',482),
('change25',25,38,'nft_5936017773737018241_5204415836265149078',482),
('change25',25,39,'nft_6003643167683903930_5231183648706814003',482),
('change25',25,40,'nft_6003735372041814769_5357121143616598083',482),
('change25',25,41,'nft_6003643167683903930_5228918547379412666',482),
('change25',25,42,'nft_5983259145522906006_5291961713732645371',482),
('change25',25,43,'nft_5782984811920491178_5391316066909580089',482),
('change25',25,44,'nft_6023679164349940429_5368811207077688205',482),
('change25',25,45,'nft_5783075783622787539_5426879658840843206',482),
('change25',25,46,'nft_5983259145522906006_5292179266711086378',482),
('change25',25,47,'nft_6003735372041814769_5343554656188526764',482),
('change25',25,48,'nft_5782984811920491178_5390920302853119554',482),
('change25',25,49,'nft_6003643167683903930_5228933953427103104',512),
('change25',25,50,'nft_5933590374185435592_5431603203743444327',523),
('change25',25,51,'nft_5913442287462908725_5429319372063661045',542),
('change25',25,52,'nft_5773725897517433693_5397846856740928345',547),
('change25',25,53,'nft_5170594532177215681_5224306392453640289',550),
('change25',25,54,'nft_5830340739074097859_5208495269217339795',550),
('change25',25,55,'nft_6012607142387778152_5433596210302712211',550),
('change25',25,56,'nft_5915502858152706668_5427387512953792566',825),
('change25',25,57,'nft_5825895989088617224_5228743347073477734',825),
('change25',25,58,'nft_5935936766358847989_5222423762258913630',956),
('change25',25,59,'nft_5935936766358847989_5199804879635242939',1023),
('change25',25,60,'nft_5935936766358847989_5235445476035161116',1032),
('change45',45,0,'stars_1',1),
('change45',45,1,'stars_2',2),
('change45',45,2,'stars_3',3),
('change45',45,3,'stars_5',5),
('change45',45,4,'stars_10',10),
('change45',45,5,'base_5170233102089322756',15),
('change45',45,6,'base_5170145012310081615',15),
('change45',45,7,'base_5168103777563050263',25),
('change45',45,8,'base_5170250947678437525',25),
('change45',45,9,'base_5170144170496491616',50),
('change45',45,10,'base_5170564780938756245',50),
('change45',45,11,'base_6028601630662853006',50),
('change45',45,12,'base_5170314324215857265',50),
('change45',45,13,'base_5170521118301225164',100),
('change45',45,14,'base_5170690322832818290',100),
('change45',45,15,'base_5168043875654172773',100),
('change45',45,16,'nft_5900177027566142759_5195050617126550326',414),
('change45',45,17,'nft_6023679164349940429_5370568316853184021',435),
('change45',45,18,'nft_5913351908466098791_5370954550377225105',441),
('change45',45,19,'nft_6023679164349940429_5317039589687321866',454),
('change45',45,20,'nft_6003735372041814769_5343728404795519157',468),
('change45',45,21,'nft_5783075783622787539_5420375811339346770',478),
('change45',45,22,'nft_5170594532177215681_5228714622332203932',482),
('change45',45,23,'nft_5832644211639321671_5422762992817179632',482),
('change45',45,24,'nft_6023679164349940429_5368482547590264355',482),
('change45',45,25,'nft_6023752243218481939_5276444980439703862',482),
('change45',45,26,'nft_5933590374185435592_5226452763705109859',482),
('change45',45,27,'nft_6028426950047957932_5474223654575301310',482),
('change45',45,28,'nft_5783075783622787539_5418299911911269895',482),
('change45',45,29,'nft_6003643167683903930_5229166852323697872',482),
('change45',45,30,'nft_5983259145522906006_5332634057593349363',482),
('change45',45,31,'nft_6003643167683903930_5231128114779676424',482),
('change45',45,32,'nft_5825895989088617224_5228929233258047558',482),
('change45',45,33,'nft_5825895989088617224_5228706294390613011',482),
('change45',45,34,'nft_5936017773737018241_5204018002034451767',482),
('change45',45,35,'nft_6023752243218481939_5264735636870425533',482),
('change45',45,36,'nft_5913442287462908725_5429449896119789704',482),
('change45',45,37,'nft_6003735372041814769_5422382389995268674',482),
('change45',45,38,'nft_5783075783622787539_5420529884701155456',482),
('change45',45,39,'nft_5782984811920491178_5384325629678219610',482),
('change45',45,40,'nft_6003767644426076664_5301022784762174635',482),
('change45',45,41,'nft_5933590374185435592_5433614017237112908',482),
('change45',45,42,'nft_5825895989088617224_5228945481119326046',482),
('change45',45,43,'nft_5170594532177215681_5393593292929654216',482),
('change45',45,44,'nft_5983259145522906006_5291917840641719931',482),
('change45',45,45,'nft_5170594532177215681_5386698680713635368',482),
('change45',45,46,'nft_5825801628657124140_5431379697940324229',482),
('change45',45,47,'nft_5913442287462908725_5429217860511620848',482),
('change45',45,48,'nft_5933590374185435592_5230992977928676690',482),
('change45',45,49,'nft_6003373314888696650_5339485217625240503',482),
('change45',45,50,'nft_5913442287462908725_5429642357899291836',482),
('change45',45,51,'nft_6003643167683903930_5228910502905669072',482),
('change45',45,52,'nft_6003735372041814769_5359696530561328419',482),
('change45',45,53,'nft_5960747083030856414_5260572185768002238',550),
('change45',45,54,'nft_5963238670868677492_5463187864957262269',619),
('change45',45,55,'nft_5960747083030856414_5231133324575011594',619),
('change45',45,56,'nft_5963238670868677492_5418294861029734881',634),
('change45',45,57,'nft_5872744075014177223_5312319115686355764',1169),
('change45',45,58,'nft_5841336413697606412_5397697610922350735',1272),
('change45',45,59,'nft_5872744075014177223_5217572991835089843',1307),
('change45',45,60,'nft_5960747083030856414_5231258037540386188',3438),
('change70',70,0,'stars_1',1),
('change70',70,1,'stars_2',2),
('change70',70,2,'stars_3',3),
('change70',70,3,'stars_5',5),
('change70',70,4,'stars_10',10),
('change70',70,5,'base_5170233102089322756',15),
('change70',70,6,'base_5170145012310081615',15),
('change70',70,7,'base_5168103777563050263',25),
('change70',70,8,'base_5170250947678437525',25),
('change70',70,9,'base_5170144170496491616',50),
('change70',70,10,'base_5170564780938756245',50),
('change70',70,11,'base_6028601630662853006',50),
('change70',70,12,'base_5170314324215857265',50),
('change70',70,13,'base_5170521118301225164',100),
('change70',70,14,'base_5170690322832818290',100),
('change70',70,15,'base_5168043875654172773',100),
('change70',70,16,'nft_5999277561060787166_5273929740216996160',426),
('change70',70,17,'nft_6003767644426076664_5325869836289470943',432),
('change70',70,18,'nft_5782984811920491178_5391134750570209644',478),
('change70',70,19,'nft_6042113507581755979_5213286202156806623',482),
('change70',70,20,'nft_6003643167683903930_5231045754486810326',482),
('change70',70,21,'nft_5999277561060787166_5274212383424811752',482),
('change70',70,22,'nft_5999277561060787166_5276158222653231249',482),
('change70',70,23,'nft_5933543975653737112_5262818170195964887',482),
('change70',70,24,'nft_6023679164349940429_5370725061684653649',482),
('change70',70,25,'nft_6003735372041814769_5344079518371972522',482),
('change70',70,26,'nft_5782984811920491178_5391294802526499918',482),
('change70',70,27,'nft_5913351908466098791_5215471584596238049',482),
('change70',70,28,'nft_5913351908466098791_5427049808265255967',482),
('change70',70,29,'nft_6003373314888696650_5341336382889551208',482),
('change70',70,30,'nft_5782984811920491178_5220050779942968876',482),
('change70',70,31,'nft_5936017773737018241_5237776191577941977',482),
('change70',70,32,'nft_6023679164349940429_5366444658622752650',482),
('change70',70,33,'nft_5825895989088617224_5228842075486708167',482),
('change70',70,34,'nft_5886756255493523118_5222017630151413854',482),
('change70',70,35,'nft_6023917088358269866_5400334325705111296',482),
('change70',70,36,'nft_5963238670868677492_5458719058859951103',516),
('change70',70,37,'nft_6003643167683903930_5228990359232604138',530),
('change70',70,38,'nft_6042113507581755979_5451864196566250830',537),
('change70',70,39,'nft_6023752243218481939_5325903873905290806',550),
('change70',70,40,'nft_5913442287462908725_5429355956595093751',550),
('change70',70,41,'nft_5933737850477478635_5433847079342476310',550),
('change70',70,42,'nft_5782988952268964995_5233738690391466796',550),
('change70',70,43,'nft_5870784783948186838_5231328427759399789',550),
('change70',70,44,'nft_5870972044522291836_5292288659528120775',585),
('change70',70,45,'nft_5983484377902875708_5237740607773894083',585),
('change70',70,46,'nft_5821205665758053411_5422677419888765149',599),
('change70',70,47,'nft_6023752243218481939_5323710099099771734',619),
('change70',70,48,'nft_5832497899283415733_5296714180945028809',619),
('change70',70,49,'nft_5870784783948186838_5206445594859564062',619),
('change70',70,50,'nft_6001538689543439169_5221929823840002869',619),
('change70',70,51,'nft_6001538689543439169_5222421954077678193',654),
('change70',70,52,'nft_6023752243218481939_5296289434449243318',687),
('change70',70,53,'nft_6001538689543439169_5235967413345872280',687),
('change70',70,54,'nft_6042113507581755979_5188160544690961551',688),
('change70',70,55,'nft_5825801628657124140_5431414311081763670',688),
('change70',70,56,'nft_5821261908354794038_5406596001475616516',688),
('change70',70,57,'nft_5981132629905245483_5335035219189722649',688),
('change70',70,58,'nft_5998981470310368313_5210984889960134992',688),
('change70',70,59,'nft_5886387158889005864_5244747627873999685',688),
('change70',70,60,'nft_5999298447486747746_5273759676691946625',757),
('change99',99,0,'stars_1',1),
('change99',99,1,'stars_2',2),
('change99',99,2,'stars_3',3),
('change99',99,3,'stars_5',5),
('change99',99,4,'stars_10',10),
('change99',99,5,'base_5170233102089322756',15),
('change99',99,6,'base_5170145012310081615',15),
('change99',99,7,'base_5168103777563050263',25),
('change99',99,8,'base_5170250947678437525',25),
('change99',99,9,'base_5170144170496491616',50),
('change99',99,10,'base_5170564780938756245',50),
('change99',99,11,'base_6028601630662853006',50),
('change99',99,12,'base_5170314324215857265',50),
('change99',99,13,'base_5170521118301225164',100),
('change99',99,14,'base_5170690322832818290',100),
('change99',99,15,'base_5168043875654172773',100),
('change99',99,16,'nft_5832644211639321671_5404501938630854922',414),
('change99',99,17,'nft_5999277561060787166_5273982890437287735',480),
('change99',99,18,'nft_5898012527257715797_5424839974577019568',482),
('change99',99,19,'nft_6028426950047957932_5199851321116614626',482),
('change99',99,20,'nft_5832644211639321671_5217434513499528722',482),
('change99',99,21,'nft_5960747083030856414_5260344990587977347',482),
('change99',99,22,'nft_5783075783622787539_5418037188761771634',495),
('change99',99,23,'nft_6023752243218481939_5283254642497579805',536),
('change99',99,24,'nft_6003767644426076664_5314551111405823511',542),
('change99',99,25,'nft_5960747083030856414_5262784227069426485',550),
('change99',99,26,'nft_6003456431095808759_5361909701439160830',585),
('change99',99,27,'nft_5998981470310368313_5199580381694688759',597),
('change99',99,28,'nft_6003456431095808759_5301148936541601376',603),
('change99',99,29,'nft_5998981470310368313_5350592844866286505',617),
('change99',99,30,'nft_6012607142387778152_5377746564414467240',619),
('change99',99,31,'nft_6012607142387778152_5434121639421837324',619),
('change99',99,32,'nft_5998981470310368313_5465639088692427940',619),
('change99',99,33,'nft_6003456431095808759_5332306613581676702',619),
('change99',99,34,'nft_6014591077976114307_5413342690723001605',619),
('change99',99,35,'nft_5983484377902875708_5224476954194894349',619),
('change99',99,36,'nft_5895603153683874485_5334666938628991016',619),
('change99',99,37,'nft_5960747083030856414_5258293782926881895',619),
('change99',99,38,'nft_6003643167683903930_5240337589814190375',619),
('change99',99,39,'nft_5897607679345427347_5359520999542928551',623),
('change99',99,40,'nft_5897607679345427347_5249238364074325401',624),
('change99',99,41,'nft_5999298447486747746_5282849493937597536',681),
('change99',99,42,'nft_5963238670868677492_5458387212506794304',688),
('change99',99,43,'nft_5886756255493523118_5224250957310757810',688),
('change99',99,44,'nft_5999298447486747746_5287346036933699345',688),
('change99',99,45,'nft_5981132629905245483_5334597596381996733',688),
('change99',99,46,'nft_6012607142387778152_5433878342409423273',757),
('change99',99,47,'nft_5882129648002794519_5390811064654930892',765),
('change99',99,48,'nft_5775966332847654507_5418261703882221861',784),
('change99',99,49,'nft_5775966332847654507_5418274915201624417',784),
('change99',99,50,'nft_5775966332847654507_5411582479981125674',784),
('change99',99,51,'nft_6005659564635063386_5413786588477945307',791),
('change99',99,52,'nft_5936085638515261992_5431725348318372036',2934),
('change99',99,53,'nft_5936085638515261992_5431767670926110719',2936),
('change99',99,54,'nft_5936085638515261992_5431771987368239804',3163),
('change99',99,55,'nft_5868503709637411929_5271493497327740935',3362),
('change99',99,56,'nft_5868503709637411929_5271941677165080677',4125),
('change99',99,57,'nft_5868503709637411929_5271566082275041400',4469),
('change99',99,58,'nft_5936043693864651359_5235895897845425593',5054),
('change99',99,59,'nft_5963238670868677492_5460617945505891761',5500),
('change99',99,60,'nft_5859442703032386168_5377492469854265905',5566);

-- The same function supplies the public odds and the draw. One Star per ticket is the baseline.
-- With 3,000,000 tickets, a 98% return on t thirds requires a weighted sum of 980,000*t.
-- Reserve at least one ticket per prize. Allocate the remaining value to small wins and
-- gifts, then spread the rest over NFTs. The 1 and 2 Star slots absorb rounding exactly.
create function shadrop_internal.change_quote(k text, fx numeric) returns jsonb
language sql stable strict set search_path='' as $$
 with prizes as (
  select p.slot,p.worth,floor(p.rub*200/fx)::bigint t
  from shadrop_internal.change_prizes p
  left join shadrop_internal.upgrade_catalog c on c.code=p.code
  where p.slug=k and (p.slot<5 or c.price=p.worth)
 ), parts as (
  select *,980000*t-3000000-120000-sum(worth-1) over() as budget,
   case when slot between 2 and 15 then 1e12/(worth*worth+t*t/9.0) else 0 end as factor
  from prizes
 ), regular as (
  select *,floor(factor*least(2340000/nullif(sum(factor) over(),0),
           budget*0.8/nullif(sum(factor*(worth-1)) over(),0)))::bigint as extra
  from parts
 ), amounts as (
  select *,1+extra+case when slot>=16 then
   floor((budget-sum(extra*(worth-1)) over())/(45.0*(worth-1)))::bigint else 0 end as n
  from regular
 ), cash as (
  select *,case when slot=1 then 980000*t-3000000-sum(n*(worth-1)) over()+1 else n end as w
  from amounts
 ), final as (
  select slot,t,worth,case when slot=0 then 3000001-sum(w) over() else w end as weight from cash
 )
 select jsonb_build_object('thirds',min(t),'weights',jsonb_agg(weight order by slot))
 from final having count(*)=61 and min(weight)>0 and sum(weight)=3000000
    and sum(weight*worth)=980000*min(t)
$$;
revoke all on function shadrop_internal.change_quote(text,numeric) from public,anon,authenticated;

create or replace function public.shadrop_rates() returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'starMicro',15000,
 'tonMicro',case when traded_at>now()-interval '5 minutes' then ton_micro end,
 'rub',case when rub_at>now()-interval '5 minutes' then rub end,
 'ttl',greatest(0,floor(extract(epoch from traded_at+interval '5 minutes'-now())*1000)),
 'changeCases',case when rub_at>now()-interval '5 minutes' and rub>0 then (
    select jsonb_object_agg(k,shadrop_internal.change_quote(k,fx.rub::numeric))
    from (select distinct slug k from shadrop_internal.change_prizes) s
 ) end)
 from shadrop_internal.fx_quotes fx
$$;

do $$
begin
 if (select count(*) from shadrop_internal.change_prizes)<>305
    or exists(select from shadrop_internal.change_prizes join shadrop_internal.case_prizes using(slug))
    or exists(select from (select distinct slug from shadrop_internal.change_prizes) b
       cross join (values(45),(83.9),(120),(180)) r(fx) where shadrop_internal.change_quote(b.slug,r.fx) is null)
 then raise exception 'Unexpected case contents, price or odds'; end if;
end $$;

create or replace function shadrop_internal.open_cases(tid bigint, cmd jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 rid uuid:=(cmd->>'request')::uuid; k text:=cmd->>'slug'; n int:=(cmd->>'quantity')::int;
 funds bigint; fee int; prev shadrop_internal.case_orders; prize shadrop_internal.upgrade_catalog;
 roll bigint; prizes jsonb:='[]'; gid text;
 quote jsonb; tickets int:=100000; picked text; credit int; cash int:=0;
begin
 if rid is null or k is null or n is null or n not between 1 and 10 then raise exception 'invalid';end if;
 select balance_thirds into funds from public.shadrop_players where telegram_id=tid and not blocked for update;
 if not found or (select maintenance from public.shadrop_settings for share) then raise exception 'locked';end if;
 select * into prev from shadrop_internal.case_orders where player=tid and request=rid;
 if found then
  if prev.slug<>k or prev.quantity<>n then raise exception 'invalid';end if;
  return jsonb_build_object('prizes',prev.prizes);
 end if;
 if left(k,6)='change' then
  select shadrop_internal.change_quote(k,rub::numeric) into quote from shadrop_internal.fx_quotes
    where rub>0 and rub_at>now()-interval '5 minutes';
  tickets:=3000000;
  fee:=(quote->>'thirds')::int*n;
  if fee is null or fee is distinct from (cmd->>'cost')::int then raise exception 'catalog';end if;
 else
  select min(p.cost)*n*3 into fee from shadrop_internal.case_prizes p
  join shadrop_internal.upgrade_catalog c on c.code=p.code and c.price=p.worth
  where p.slug=k having sum(weight)=100000 and min(p.cost)=max(p.cost);
  if fee is null or fee is distinct from (cmd->>'cost')::int then raise exception 'invalid';end if;
 end if;
 if funds<fee then raise exception 'funds';end if;
 update public.shadrop_players set balance_thirds=funds-fee where telegram_id=tid;
 insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
 values(tid,'case:'||tid||':'||rid,'stake',-fee,'THIRD');
 for i in 1..n loop
  loop
   roll:=('x'||left(replace(gen_random_uuid()::text,'-',''),8))::bit(32)::bigint;
   exit when roll<(4294967296::bigint/tickets)*tickets;
  end loop;
  if quote is not null then
   select code,worth into strict picked,credit from (
    select code,worth,slot,sum((quote->'weights'->>slot)::int) over(order by slot) cap
    from shadrop_internal.change_prizes where slug=k
   ) t where t.cap>roll%tickets order by t.slot limit 1;
   if left(picked,6)='stars_' then
    cash:=cash+credit*3;
    prizes:=prizes||jsonb_build_array(jsonb_build_object('code',picked,'stars',credit));
    perform shadrop_internal.live_win(tid,clock_timestamp(),null,credit*3);
    continue;
   end if;
   select * into strict prize from shadrop_internal.upgrade_catalog where code=picked and price=credit;
  else
   select c.* into strict prize from (
    select code,slot,sum(weight) over(order by slot) cap from shadrop_internal.case_prizes where slug=k
   ) t join shadrop_internal.upgrade_catalog c using(code)
   where t.cap>roll%tickets order by t.slot limit 1;
  end if;
  gid:='case:'||tid||':'||rid||':'||i;
  insert into public.shadrop_inventory(telegram_id,gift_id,name,collection,image,price)
  values(tid,gid,prize.name,prize.collection,prize.image,prize.price);
  prizes:=prizes||jsonb_build_array(jsonb_build_object('code',prize.code,'gift_id',gid));
  perform shadrop_internal.live_win(tid,clock_timestamp(),prize.code,prize.price*3);
 end loop;
 if cash>0 then
  update public.shadrop_players set balance_thirds=balance_thirds+cash where telegram_id=tid;
  insert into public.shadrop_transactions(telegram_id,operation_id,type,amount,currency)
  values(tid,'case_win:'||tid||':'||rid,'win',cash,'THIRD');
 end if;
 delete from public.shadrop_live_wins where id in (select id from public.shadrop_live_wins order by id desc offset 20);
 insert into shadrop_internal.case_orders(player,request,slug,quantity,cost,prizes) values(tid,rid,k,n,fee,prizes);
 return jsonb_build_object('prizes',prizes);
end $$;

-- Keep existing history, play-day accounting and the reporting fallbacks in sync with cash prizes.
do $$
declare patch record; src text;
begin
 for patch in select * from (values
 ('shadrop_internal.record_play()', 'sum(c.price::bigint*3)', 'sum(coalesce((j->>''stars'')::bigint,c.price::bigint)*3)'),
 ('shadrop_internal.record_play()', 'join shadrop_internal.upgrade_catalog c on c.code=j', 'left join shadrop_internal.upgrade_catalog c on c.code=j'),
 ('shadrop_internal.record_play()', 'having count(*)=jsonb_array_length(new.prizes)', 'having count(coalesce((j->>''stars'')::int,c.price))=jsonb_array_length(new.prizes)'),
 ('shadrop_internal.wallet_page(bigint,jsonb)', 'sum(c.price*3) total,string_agg(c.name,', 'sum(coalesce((j->>''stars'')::int,c.price)*3) total,string_agg(coalesce(c.name,''На баланс''),'),
 ('shadrop_internal.wallet_page(bigint,jsonb)', 'join shadrop_internal.upgrade_catalog c on c.code=j', 'left join shadrop_internal.upgrade_catalog c on c.code=j'),
 ('public.shadrop_owner_analytics(date,date,boolean)', 'sum(g.price::bigint*3) as prize from jsonb_array_elements', 'sum(coalesce((j->>''stars'')::bigint,g.price::bigint)*3) as prize from jsonb_array_elements'),
 ('public.shadrop_owner_analytics(date,date,boolean)', 'count(g.price)=c.quantity', 'count(coalesce((j->>''stars'')::int,g.price))=c.quantity'),
 ('public.shadrop_owner_profit(date,date)', 'count(c.price)=o.quantity then sum(c.price::bigint*3)', 'count(coalesce((j->>''stars'')::int,c.price))=o.quantity then sum(coalesce((j->>''stars'')::bigint,c.price::bigint)*3)')
 ) p(fn,oldtext,newtext) loop
  src:=pg_get_functiondef(patch.fn::regprocedure);
  if strpos(src,patch.oldtext)=0 then raise exception 'Unexpected version of %',patch.fn; end if;
  execute replace(src,patch.oldtext,patch.newtext);
 end loop;
end $$;
commit;
