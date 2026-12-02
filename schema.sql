-- vanta-adminmenu: warnings given with the panel or /warn. Created on start if it doesn't exist
-- (an existing player_warns table from qb-core's sql is used as it is).
CREATE TABLE IF NOT EXISTS `player_warns` (
  `id` int(11) NOT NULL AUTO_INCREMENT,
  `senderIdentifier` varchar(50) DEFAULT NULL,
  `targetIdentifier` varchar(50) DEFAULT NULL,
  `reason` text DEFAULT NULL,
  `warnId` varchar(50) DEFAULT NULL,
  PRIMARY KEY (`id`),
  KEY `targetIdentifier` (`targetIdentifier`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
