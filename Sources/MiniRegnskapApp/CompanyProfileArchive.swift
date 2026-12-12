import Foundation
import MiniRegnskapCore

/// Removing a company from navigation never removes its ledger or documents.
enum CompanyProfileArchive {
    static func removing(_ id:UUID,from profiles:[CompanyProfile]) throws -> (remaining:[CompanyProfile],removed:CompanyProfile) {
        guard profiles.count>1,let profile=profiles.first(where:{$0.id==id}) else{
            throw LedgerError("Behold minst ett firma. Opprett eller gjenopprett et annet firma først.")
        }
        return (profiles.filter{$0.id != id},profile)
    }
    static func restoring(_ profile:CompanyProfile,to profiles:[CompanyProfile]) throws -> [CompanyProfile] {
        guard !profiles.contains(where:{$0.id==profile.id}) else{throw LedgerError("Firmaet finnes allerede i listen.")}
        return profiles+[profile]
    }
}
