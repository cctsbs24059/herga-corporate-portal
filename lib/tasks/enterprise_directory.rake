# frozen_string_literal: true

namespace :enterprise_directory do
  desc "Register the initial HERGA enterprise forest and domains"

  task register: :environment do
    puts "============================================================"
    puts "HERGA CORPORATE PORTAL"
    puts "ENTERPRISE DIRECTORY REGISTRATION"
    puts "Generated: #{Time.current}"
    puts "============================================================"

    begin
      result = ActiveDirectory::ForestRegistration.new.call

      forest = result.fetch(:forest)
      domains = result.fetch(:domains)

      puts
      puts "SECTION A - FOREST REGISTRATION"
      puts "------------------------------------------------------------"
      puts "Forest ID: #{forest.id}"
      puts "Forest name: #{forest.name}"
      puts "Root domain: #{forest.root_domain}"
      puts "Functional level: #{forest.functional_level}"
      puts "Status: #{forest.status}"
      puts "Discovery enabled: #{forest.discovery_enabled?}"
      puts "Forests created: #{result[:forests_created]}"
      puts "Existing forests retained: #{result[:forests_existing]}"

      puts
      puts "SECTION B - DOMAIN REGISTRATION"
      puts "------------------------------------------------------------"

      domains.each do |domain|
        puts
        puts "Domain ID: #{domain.id}"
        puts "DNS name: #{domain.dns_name}"
        puts "NetBIOS name: #{domain.netbios_name}"
        puts "Domain type: #{domain.domain_type}"
        puts "Functional level: #{domain.functional_level}"
        puts "Parent: #{domain.parent_domain&.dns_name || 'None'}"
        puts "PDC emulator: #{domain.pdc_emulator}"
        puts "Hierarchy depth: #{domain.hierarchy_depth}"
        puts "Hierarchy path: #{domain.hierarchy_path}"
        puts "Discovery enabled: #{domain.discovery_enabled?}"
        puts "Status: #{domain.status}"
      end

      puts
      puts "SECTION C - REGISTRATION SUMMARY"
      puts "------------------------------------------------------------"
      puts "Forests created: #{result[:forests_created]}"
      puts "Forests retained: #{result[:forests_existing]}"
      puts "Domains created: #{result[:domains_created]}"
      puts "Domains retained: #{result[:domains_existing]}"
      puts "Registered domains: #{domains.count}"
      puts "Forest domain inventory: #{forest.domain_count}"
      puts "Infrastructure assets: #{InfrastructureAsset.count}"

      puts
      puts "============================================================"
      puts "REGISTRATION RESULT"
      puts "============================================================"
      puts "Active Directory changes: NONE"
      puts "Live LDAP discovery: NONE"
      puts "Infrastructure reassignment: NONE"
      puts "OVERALL RESULT: PASS"
      puts "============================================================"

    rescue ActiveDirectory::ForestRegistration::RegistrationError => error
      warn
      warn "============================================================"
      warn "REGISTRATION RESULT: FAIL"
      warn "Error: #{error.message}"
      warn "============================================================"

      abort "Enterprise directory registration failed"
    end
  end

  desc "Display registered enterprise directory forests and domains"

  task inventory: :environment do
    puts "============================================================"
    puts "HERGA CORPORATE PORTAL"
    puts "ENTERPRISE DIRECTORY INVENTORY"
    puts "============================================================"

    DirectoryForest.ordered.each do |forest|
      puts
      puts "Forest: #{forest.name}"
      puts "Functional level: #{forest.functional_level}"
      puts "Status: #{forest.status}"
      puts "Discovery enabled: #{forest.discovery_enabled?}"
      puts "Registered domains: #{forest.domain_count}"
      puts "------------------------------------------------------------"

      forest.directory_domains.ordered.each do |domain|
        indentation = "  " * domain.hierarchy_depth

        puts "#{indentation}#{domain.dns_name}"
        puts "#{indentation}  Type: #{domain.domain_type}"
        puts "#{indentation}  NetBIOS: #{domain.netbios_name}"
        puts "#{indentation}  Status: #{domain.status}"
        puts "#{indentation}  Discovery: #{domain.discovery_status}"
      end
    end

    puts
    puts "============================================================"
    puts "Total forests: #{DirectoryForest.count}"
    puts "Total domains: #{DirectoryDomain.count}"
    puts "Total domain controllers: #{DirectoryDomainController.count}"
    puts "Total sites: #{DirectorySite.count}"
    puts "Total subnets: #{DirectorySubnet.count}"
    puts "Total trusts: #{DirectoryTrust.count}"
    puts "============================================================"
  end
end
