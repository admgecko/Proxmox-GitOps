# Filesystem

Common.directories(self, [ (app = node['git']['dir']['app']),
   node['git']['dir']['custom'], node['git']['dir']['data'], "#{app}/gitea-repositories", "#{app}/log",
   node['git']['dir']['workspace'], node['runner']['dir']['app'] ])

# Packages

Common.packages(self, %w(git acl python3-pip ansible nodejs ruby-full python3-proxmoxer ruby-websocket-driver))

execute 'prepare_install_ansible_module_proxmox' do
  command 'ansible-galaxy collection install community.general community.proxmox'
  environment 'HOME' => '/tmp'
  user 'root'
  not_if "ansible-galaxy collection list | grep -q community.general && ansible-galaxy collection list | grep -q community.proxmox"
end

# Self-management

ssh_dir = "#{node['git']['dir']['home']}/.ssh"
runtime_key = "#{ssh_dir}/#{node['id']}"

directory ssh_dir do
  owner node['app']['user']
  group node['app']['group']
  mode '0700'
end

# Keep the shared key private, but give the application user its own copy.
file runtime_key do
  content lazy { ::File.read(node['key']) }
  owner node['app']['user']
  group node['app']['group']
  mode '0600'
end

file "#{ssh_dir}/config" do
  content <<~CONF
    Host #{node['host']}
      HostName #{node['host']}
      IdentityFile #{runtime_key}
      IdentitiesOnly yes
      StrictHostKeyChecking no
  CONF
  owner node['app']['user']
  group node['app']['group']
  mode '0600'
end

# Runtime

node.run_state['user_login']     = Env.get(self, 'user_login')
node.run_state['user_password']  = Env.get(self, 'user_password')
