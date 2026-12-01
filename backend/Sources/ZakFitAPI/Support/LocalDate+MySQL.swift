import FluentMySQLDriver
import MySQLNIO

/// Lecture et écriture directes dans une colonne DATE. Sans cette conformité, le pilote ne sait pas
/// relire une DATE en LocalDate : il la reçoit au format binaire, pas en texte « AAAA-MM-JJ ».
extension LocalDate: MySQLDataConvertible {
    init?(mysqlData: MySQLData) {
        guard let time = mysqlData.time, let year = time.year, let month = time.month, let day = time.day else {
            return nil
        }
        self.init(year: Int(year), month: Int(month), day: Int(day))
    }

    var mysqlData: MySQLData? {
        MySQLData(time: MySQLTime(year: UInt16(year), month: UInt16(month), day: UInt16(day)))
    }
}
