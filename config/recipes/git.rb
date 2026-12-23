ruby_block "#{self.recipe_name}_install" do block do
  res = begin
    Utils.download(self, "#{node['git']['dir']['app']}/gitea",
      "#{node['git']['app']['mirror']}#{node['git']['app']['version']}/gitea-#{node['git']['app']['version']}-linux-#{Utils.arch()}")
  rescue
    Utils.install(self, owner: "go-gitea", repo: "gitea", app_dir: node['git']['dir']['app'], name: "gitea")
  end
  node.run_state["#{self.recipe_name}_updated"] = res.respond_to?(:updated_by_last_action?) ? res.updated_by_last_action? : !!res
end end

template "#{node['git']['dir']['app']}/app.ini" do
  source 'git_app.ini.erb'
  owner node['app']['user']
  group node['app']['group']
  mode '0644'
  variables(host: node['git']['domain'], root_url: (Env.get(self, 'gitea_domain').to_s.strip.present? ? "https://#{node['git']['domain']}/" : "http://#{node['host']}:#{node['git']['port']['http']}/"),
    app_user: node['app']['user'], ssh_user: node['app']['config'],
    app_dir: node['git']['dir']['app'], home_dir: node['git']['dir']['home'],
    http_port: node['git']['port']['http'], ssh_port: node['git']['port']['ssh'],
    org_main: node['git']['org']['main'])
  action :create_if_missing
end

include_recipe('config::customize') if node['git']['conf']['customize']

ruby_block "#{self.recipe_name}_application" do block do
  Common.application(self, cookbook_name, user: node['app']['user'], cwd: node['git']['dir']['data'],
    actions: (node.run_state["#{self.recipe_name}_updated"] && Mixlib::ShellOut.new("systemctl is-active --quiet #{cookbook_name}").run_command.exitstatus.zero?) ? [:enable, :force_restart] : [:enable, :start],
    exec: "#{node['git']['dir']['app']}/gitea web --config #{node['git']['dir']['app']}/app.ini --custom-path #{node['git']['dir']['custom']}",
    unit: { 'Service' => { 'Environment' => "USER=#{node['app']['user']} HOME=#{node['git']['dir']['home']}" } },
    subscribe: ["template[#{node['git']['dir']['app']}/app.ini]", "remote_file[#{node['git']['dir']['app']}/gitea]"] )
end end

require 'shellwords'

ruby_block 'config_gitea_entra_oidc' do
  block do
    tenant_id = Env.get(self, 'entra_tenant_id').to_s.strip
    client_id = Env.get(self, 'entra_client_id').to_s.strip
    client_secret = ENV['ENTRA_CLIENT_SECRET'].to_s

    # Leave local Gitea authentication unchanged until all Entra credentials exist.
    next if tenant_id.empty? || client_id.empty? || client_secret.empty?

    binary = "#{node['git']['dir']['app']}/gitea"
    config = "#{node['git']['dir']['app']}/app.ini"
    base = [binary, 'admin', 'auth']
    global = ['--config', config].map { |arg| Shellwords.escape(arg) }.join(' ')
    list = Mixlib::ShellOut.new("#{base.map { |arg| Shellwords.escape(arg) }.join(' ')} list #{global}",
      user: node['app']['user'], environment: { 'HOME' => node['git']['dir']['home'] }).run_command
    list.error!

    source_id = list.stdout.each_line.filter_map do |line|
      match = line.match(/^\s*(\d+)\s+entra(?:\s|$)/)
      match && match[1]
    end.first

    action = source_id ? 'update-oauth' : 'add-oauth'
    identity = source_id ? ['--id', source_id] : ['--name', 'entra']
    discovery = "https://login.microsoftonline.com/#{tenant_id}/v2.0/.well-known/openid-configuration"
    args = identity + [
      '--provider', 'openidConnect',
      '--key', client_id,
      '--auto-discover-url', discovery
    ]
    command = (base + [action] + args).map { |arg| Shellwords.escape(arg) }.join(' ')
    command += " --secret \"$ENTRA_CLIENT_SECRET\" #{global}"
    result = Mixlib::ShellOut.new(command, user: node['app']['user'],
      environment: { 'HOME' => node['git']['dir']['home'], 'ENTRA_CLIENT_SECRET' => client_secret },
      log_level: :nothing).run_command
    result.error!
  end
end

